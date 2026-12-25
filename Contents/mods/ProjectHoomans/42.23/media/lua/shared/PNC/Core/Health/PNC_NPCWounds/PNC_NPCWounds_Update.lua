PNC = PNC or {}
require "PNC/Core/Health/PNC_NPCWounds/PNC_NPCWounds_OrdinaryInfection"
require "PNC/Core/Health/PNC_NPCWounds/PNC_NPCWounds_Physiology"

local Wounds = PNC.NPCWounds
local Internal = Wounds.Internal
local Core = PNC.Core
local Const = PNC.Const
local Dressing = require "PNC/Core/Health/PNC_NPCWounds/PNC_NPCWounds_Dressing"

local function npcHasTrait(record, traitID)
    return type(record) == "table"
        and PNC.NPCTraits ~= nil
        and type(PNC.NPCTraits.HasTrait) == "function"
        and PNC.NPCTraits.HasTrait(record, traitID) == true
end

local function woundHealTraitMultiplier(record)
    local mult = 1.0
    if npcHasTrait(record, "pnc_slow_healer") then
        mult = mult * 0.65
    end
    return mult
end

local function healWound(record, body, partId, wound, amount, minRemaining)
    local damage = math.max(0, tonumber(wound.damage) or tonumber(wound.severity) or 0)
    local floor = math.max(0, tonumber(minRemaining) or 0)
    local maxHealable = math.max(0, damage - floor)
    local healed = math.min(maxHealable, math.max(0, tonumber(amount) or 0))
    if healed > 0 then
        Wounds.ApplyBodyHealing(record, healed, partId)
        wound.damage = damage - healed
        wound.severity = math.max(0, (tonumber(wound.severity) or damage) - healed)
    end
    if (damage - healed) > 0.001 then return healed, false end
    if (wound.dressingLifeTracked and not wound.virtualDressing) or wound.splintItem then
        wound.dressingHealed = true
        wound.bleedingRate = 0
        wound.woundInfectionLevel, wound.infectedWound = 0, false
    else
        body.wounds[partId] = nil
    end
    Internal.EmitWoundStateChange(record, partId, "wound_healed", wound)
    return healed, true
end

local function foreignObjectHealFloor(wound, stats)
    if wound.haveBullet == true or wound.haveGlass == true then
        local initial = math.max(
            tonumber(wound.bandageInitialDamage) or 0,
            tonumber(wound.initialDamage) or 0,
            tonumber(wound.damage) or 0,
            tonumber(stats and stats.damage) or 10
        )
        wound.initialDamage = initial
        return initial * (tonumber(stats and stats.healCapRatio) or 0.50)
    end
    return 0
end

-- Canonical wound healing descriptor shared by simulation and the Health Tab
-- debug inspector so displayed cure rates, ETAs, caps, and pause reasons
-- always match real simulation math across every wound type.
function Wounds.DescribeWoundHealing(wound, currentHour, stats)
    if type(wound) ~= "table" then return nil end
    local wType = Wounds.NormalizeWoundType and Wounds.NormalizeWoundType(wound.type)
        or tostring(wound.type or "scratch")
    stats = stats or (Internal.WoundStats and Internal.WoundStats[wType]) or nil
    local remaining = math.max(0, tonumber(wound.damage) or tonumber(wound.severity) or 0)
    local initial = math.max(
        remaining,
        tonumber(wound.bandageInitialDamage) or 0,
        tonumber(wound.initialDamage) or 0,
        tonumber(stats and stats.damage) or remaining
    )
    local healed = math.max(0, initial - remaining)
    local bleed = math.max(0, tonumber(wound.bleedingRate) or 0)
    if wound.dressingHealed == true or remaining <= 0.001 then
        return {
            status = "healed", healed = initial, initial = initial, remaining = 0,
            ratePerHour = 0, etaHours = 0, capRemaining = 0, bleedingRate = 0, reason = "healed",
        }
    end
    local infPenalty = math.max(0.35, 1 - (tonumber(wound.woundInfectionLevel) or 0) * 0.06)
    local floor = foreignObjectHealFloor(wound, stats)
    local rate = 0
    local reason = nil
    if wType == "fracture" then
        if wound.splinted == true then
            local multiplier = Dressing.NativeMultiplierPerWorldHour() or 3600
            local factor = tonumber(wound.splintFactor) or 1
            rate = math.max(tonumber(stats and stats.healRatePerHour) or 0.90, (0.00005 * factor) * multiplier)
            reason = "splinted"
        else
            rate = tonumber(stats and stats.naturalHealRatePerHour) or 0.20
            reason = "unsplinted_natural"
        end
    elseif wound.bandaged == true then
        if wound.bandageDirty == true and not wound.dressingLifeTracked then
            return {
                status = "paused", healed = healed, initial = initial, remaining = remaining,
                ratePerHour = 0, etaHours = nil, capRemaining = floor, bleedingRate = bleed,
                reason = "dirty_bandage",
            }
        end
        local baseRate = tonumber(wound.healRatePerWorldHour)
            or tonumber(stats and stats.healRatePerHour)
            or tonumber(Const.BANDAGE_HEAL_PER_WORLD_HOUR) or 1.5
        if wound.stitched == true and stats and tonumber(stats.stitchedBandagedHealRatePerHour) then
            baseRate = math.max(baseRate, tonumber(stats.stitchedBandagedHealRatePerHour))
        end
        rate = math.max(0.01, baseRate * infPenalty)
        reason = "bandaged"
    else
        if stats and stats.closedSelfHealing == true then
            rate = tonumber(stats.healRatePerHour) or 3.0
            reason = "self_healing"
        elseif wound.stitched == true then
            rate = (tonumber(stats and stats.stitchedHealRatePerHour) or 1.10) * infPenalty
            reason = "stitched"
        elseif wound.cauterized == true then
            rate = (tonumber(stats and stats.cauterizedHealRatePerHour) or 0.85) * infPenalty
            reason = "cauterized"
        elseif stats and (tonumber(stats.naturalHealRatePerHour) or 0) > 0
            and wound.infectedWound ~= true
        then
            rate = tonumber(stats.naturalHealRatePerHour) * infPenalty
            reason = "natural_clotting"
        else
            local pauseReason = bleed > 0 and "open_bleeding"
                or (wound.infectedWound == true and "infected" or "needs_bandage")
            return {
                status = "paused", healed = healed, initial = initial, remaining = remaining,
                ratePerHour = 0, etaHours = nil, capRemaining = floor, bleedingRate = bleed,
                reason = pauseReason,
            }
        end
    end
    if floor > 0 and remaining <= (floor + 0.01) then
        return {
            status = "capped", healed = healed, initial = initial, remaining = remaining,
            ratePerHour = 0, etaHours = nil, capRemaining = floor, bleedingRate = bleed,
            reason = wound.haveBullet == true and "extract_bullet" or "extract_glass",
        }
    end
    local healable = math.max(0, remaining - floor)
    local eta = rate > 0 and (healable / rate) or nil
    return {
        status = "healing", healed = healed, initial = initial, remaining = remaining,
        ratePerHour = rate, etaHours = eta, capRemaining = floor, bleedingRate = bleed,
        reason = reason,
    }
end

function Wounds.DescribeBodyHealthMath(body, healthState, isHardy, isSleeping, currentHour)
    body = type(body) == "table" and body or {}
    local woundHealPerHour = 0
    for _, wound in pairs(body.wounds or {}) do
        local info = Wounds.DescribeWoundHealing(wound, currentHour)
        if info and info.status == "healing" then
            woundHealPerHour = woundHealPerHour + (tonumber(info.ratePerHour) or 0)
        end
    end
    local bleedPerSec = math.max(0, tonumber(body.bleedingRate) or 0)
    local passivePerHour = 0
    local passivePauseReason = nil
    if tostring(healthState or "normal") ~= "normal" then
        passivePauseReason = tostring(healthState or "downed")
    elseif bleedPerSec > 0 then
        passivePauseReason = "bleeding"
    else
        local ailments = type(body.wholeBodyAilments) == "table" and body.wholeBodyAilments or nil
        local dehyd = ailments and ailments.dehydration
        local starv = ailments and ailments.starvation
        local inf = body.infection
        if (type(dehyd) == "table" and (tonumber(dehyd.severity) or 0) >= 0.5)
            or (type(starv) == "table" and (tonumber(starv.severity) or 0) >= 0.5)
        then
            passivePauseReason = "needs"
        elseif type(inf) == "table" and inf.active == true and inf.nonLethalFever ~= true
            and (tonumber(inf.progress) or 0) >= 0.5
        then
            passivePauseReason = "knox"
        else
            passivePerHour = (isSleeping and 2.4 or 1.2) * (isHardy and 1.25 or 1.0)
        end
    end
    return {
        woundHealPerHour = woundHealPerHour,
        passivePerHour = passivePerHour,
        passivePauseReason = passivePauseReason,
        bleedPerSec = bleedPerSec,
        netPerHour = woundHealPerHour + passivePerHour,
    }
end

local function updateFracture(record, body, partId, wound, currentHour)
    if wound.type ~= "fracture" or wound.dressingHealed then return false, false end
    local elapsed = math.max(0, currentHour - (tonumber(wound.lastFractureHealHour) or currentHour))
    wound.lastFractureHealHour = currentHour
    if elapsed == 0 then return false, false end
    local stats = Internal.WoundStats and Internal.WoundStats.fracture or nil
    local rate
    if wound.splinted == true then
        local multiplier = Dressing.NativeMultiplierPerWorldHour() or 3600
        local factor = tonumber(wound.splintFactor) or 1
        rate = math.max(tonumber(stats and stats.healRatePerHour) or 0.90, (0.00005 * factor) * multiplier)
    else
        rate = tonumber(stats and stats.naturalHealRatePerHour) or 0.20
    end
    local healed, finished = healWound(record, body, partId, wound, elapsed * rate, 0)
    return finished == true, healed > 0
end

local function updateBandagedWound(record, body, partId, wound, currentHour)
    local discreteChanged, microChanged, dirtyFlipped = false, false, false
    local stats = Internal.WoundStats and Internal.WoundStats[tostring(wound.type or "")] or nil
    if wound.bandageHealedPoints == nil then wound.bandageHealedPoints = 0; discreteChanged = true end
    if wound.bandageInitialDamage == nil then
        wound.bandageInitialDamage = math.max(0, (tonumber(wound.damage) or tonumber(wound.severity) or 0) + (tonumber(wound.bandageHealedPoints) or 0))
        discreteChanged = true
    end
    if not wound.dressingLifeTracked and (tonumber(wound.lastHealWorldHour) or 0) <= 0 then
        wound.lastHealWorldHour = currentHour
        wound.bandageAppliedWorldHour = currentHour
        wound.dirtyAtWorldHour = currentHour + (tonumber(Const.BANDAGE_DIRTY_AFTER_WORLD_HOURS) or 8)
        wound.healAtWorldHour = 0
        discreteChanged = true
    end
    if wound.dressingHealed == true then return discreteChanged, microChanged, false end
    if wound.bandageDirty == true and not wound.dressingLifeTracked then return discreteChanged, microChanged, false end
    local lastHealHour = tonumber(wound.lastHealWorldHour) or currentHour
    local dirtyAtHour = tonumber(wound.dirtyAtWorldHour) or math.huge
    local healUntilHour = wound.dressingLifeTracked and currentHour or math.min(currentHour, dirtyAtHour)
    local healElapsed = math.max(0, healUntilHour - lastHealHour)
    if healElapsed > 0 and wound.type ~= "fracture" then
        local baseRate = tonumber(wound.healRatePerWorldHour)
            or tonumber(stats and stats.healRatePerHour)
            or tonumber(Const.BANDAGE_HEAL_PER_WORLD_HOUR) or 1.5
        if wound.stitched == true and stats and tonumber(stats.stitchedBandagedHealRatePerHour) then
            baseRate = math.max(baseRate, tonumber(stats.stitchedBandagedHealRatePerHour))
        end
        local infPenalty = math.max(0.35, 1 - (tonumber(wound.woundInfectionLevel) or 0) * 0.06)
        local healRate = math.max(0.01, baseRate * infPenalty * woundHealTraitMultiplier(record))
        wound.lastHealWorldHour = healUntilHour
        local minFloor = foreignObjectHealFloor(wound, stats)
        local healed, finished = healWound(record, body, partId, wound, healElapsed * healRate, minFloor)
        wound.bandageHealedPoints = math.max(0, tonumber(wound.bandageHealedPoints) or 0) + healed
        if finished then
            discreteChanged = true
        elseif healed > 0 then
            microChanged = true
        end
    end
    if body.wounds[partId] and not wound.bandageDirty and currentHour >= dirtyAtHour then
        wound.bandageDirty = true
        wound.bandageLife = 0
        wound.lastHealWorldHour = currentHour
        discreteChanged = true
        dirtyFlipped = true
        if Wounds.InvalidateProjection then Wounds.InvalidateProjection(record, "bandage_dirty") end
        Internal.EmitWoundStateChange(record, partId, "bandage_dirty", wound)
        if PNC.MedicalCareService and PNC.MedicalCareService.RequestNPC then
            PNC.MedicalCareService.RequestNPC(record, {
                source = "bandage_dirty",
                sourceRef = tostring(record.id) .. ":" .. tostring(partId),
                severity = tonumber(wound.damage) or 15,
                incapacitated = record.health and record.health.state == "incapacitated",
            })
        end
    end
    return discreteChanged, microChanged, dirtyFlipped
end

-- Unified healing pass for non-bandaged wounds:
--  * bruises (closedSelfHealing = true) heal cleanly like already-bandaged wounds
--  * stitched / cauterized deep wounds heal without requiring a second bandage
--  * clean unbandaged scratches & burns clot/heal slowly instead of staying permanent
--  * lodged bullets/glass cap healing at 50% until extracted
local function updateUnbandagedWoundHealing(record, body, partId, wound, currentHour)
    if wound.dressingHealed == true or wound.bandaged == true or wound.type == "fracture" then
        return false, false
    end
    local stats = Internal.WoundStats and Internal.WoundStats[tostring(wound.type or "")] or nil
    if not stats then return false, false end
    local rate = 0
    if stats.closedSelfHealing == true then
        rate = tonumber(stats.healRatePerHour) or 3.0
    elseif wound.stitched == true then
        rate = tonumber(stats.stitchedHealRatePerHour) or 1.10
    elseif wound.cauterized == true then
        rate = tonumber(stats.cauterizedHealRatePerHour) or 0.85
    elseif (tonumber(stats.naturalHealRatePerHour) or 0) > 0
        and wound.infectedWound ~= true
    then
        rate = tonumber(stats.naturalHealRatePerHour)
    end
    if rate <= 0 then return false, false end
    if (tonumber(wound.lastNaturalHealHour) or 0) <= 0 then
        wound.lastNaturalHealHour = currentHour
        return false, false
    end
    local elapsed = math.max(0, currentHour - (tonumber(wound.lastNaturalHealHour) or currentHour))
    if elapsed <= 0 then return false, false end
    wound.lastNaturalHealHour = currentHour
    local infPenalty = math.max(0.35, 1 - (tonumber(wound.woundInfectionLevel) or 0) * 0.06)
    local minFloor = foreignObjectHealFloor(wound, stats)
    local healed, finished = healWound(record, body, partId, wound, elapsed * rate * infPenalty * woundHealTraitMultiplier(record), minFloor)
    return finished == true, healed > 0
end

local function updatePassiveBodyRecovery(record, body, health, currentHour)
    if not health or health.state ~= "normal" then return false end
    if (tonumber(body.bleedingRate) or 0) > 0 then
        body.lastPassiveHealHour = currentHour
        return false
    end
    local ailments = type(body.wholeBodyAilments) == "table" and body.wholeBodyAilments or nil
    if ailments then
        local dehyd = ailments.dehydration
        local starv = ailments.starvation
        if (type(dehyd) == "table" and (tonumber(dehyd.severity) or 0) >= 0.5)
            or (type(starv) == "table" and (tonumber(starv.severity) or 0) >= 0.5)
        then
            body.lastPassiveHealHour = currentHour
            return false
        end
    end
    local inf = body.infection
    if type(inf) == "table" and inf.active == true and inf.nonLethalFever ~= true
        and (tonumber(inf.progress) or 0) >= 0.5
    then
        body.lastPassiveHealHour = currentHour
        return false
    end
    if (tonumber(body.lastPassiveHealHour) or 0) <= 0 then
        body.lastPassiveHealHour = currentHour
        return false
    end
    local elapsed = math.max(0, currentHour - (tonumber(body.lastPassiveHealHour) or currentHour))
    if elapsed <= 0 then return false end
    body.lastPassiveHealHour = currentHour
    local rt = record.runtime
    local sleeping = rt and rt.facilityActivity and tostring(rt.facilityActivity.capability or "") == "sleep"
    local baseRate = sleeping and 2.4 or 1.2
    if npcHasTrait(record, "pnc_hardy") then
        baseRate = baseRate * 1.25
    end
    if npcHasTrait(record, "pnc_hemophiliac") then
        baseRate = baseRate * 0.75
    end
    if npcHasTrait(record, "pnc_slow_healer") then
        baseRate = baseRate * 0.65
    end
    local delta = elapsed * baseRate
    local changed = false
    for i = 1, #Wounds.PartOrder do
        local partId = Wounds.PartOrder[i]
        local partHealth = body.parts[partId]
        local wound = body.wounds[partId]
        local hasOpenBleed = wound ~= nil and wound.dressingHealed ~= true
            and wound.bandaged ~= true and (tonumber(wound.bleedingRate) or 0) > 0
        if partHealth and not hasOpenBleed then
            local cur = tonumber(partHealth.current) or 0
            local maxV = math.max(1, tonumber(partHealth.max) or 100)
            if cur < maxV then
                partHealth.current = math.min(maxV, cur + delta)
                changed = true
            end
        end
    end
    if changed then
        Wounds.SyncOverallHealth(record)
    end
    return changed
end

local function applyBleeding(record, zombie, body, health, now)
    if body.lastBleedAt <= 0 then body.lastBleedAt = now; return false end
    local elapsed = now - body.lastBleedAt
    if elapsed < (tonumber(Const.WOUND_BLEED_UPDATE_MS) or 1000) then return false end
    body.lastBleedAt = now
    if health.state ~= "normal" or (tonumber(body.bleedingRate) or 0) <= 0 then return false end
    local bleedMult = npcHasTrait(record, "pnc_hemophiliac") and 1.35 or 1.0
    local bleedDamage = body.bleedingRate * bleedMult * math.min(10, elapsed / 1000)
    -- Systemic blood loss drains overall body HP without targeting a vital
    -- part for instant death, so bleeding out reliably incapacitates the NPC.
    PNC.Health.ApplyDamage(record, zombie, {
        amount = bleedDamage, type = "blood_loss", attackerKind = "wound",
    })
    if health.state ~= "normal" or record.alive == false then return true end
    record.runtime = record.runtime or {}
    if now - (tonumber(record.runtime.lastWoundDirtyAt) or 0) >= (tonumber(Const.WOUND_DIRTY_FLUSH_MS) or 5000) then
        record.runtime.lastWoundDirtyAt = now
        if PNC.Registry and PNC.Registry.MarkDirty then PNC.Registry.MarkDirty(record, "health") end
    end
    return true
end

function Wounds.Update(record, zombie, now)
    local health = record and record.health or nil
    local body = health and Wounds.Ensure(record) or nil
    local infection = body and body.infection or nil
    if not body or record.alive == false then return false end
    local currentHour = Internal.WorldHour()
    local discreteChanged, microChanged, alreadyInvalidated = false, false, false
    if infection and infection.active == true then
        local prevStage, prevActive = infection.stage, infection.active == true
        if Internal.RefreshInfectionState(record, currentHour, false, zombie) then microChanged = true end
        if infection.stage ~= prevStage or (infection.active == true) ~= prevActive then
            discreteChanged = true
            alreadyInvalidated = true
        end
        if infection.nonLethalFever ~= true and (infection.pendingFatal == true
            or currentHour >= (tonumber(infection.fatalAtWorldHour) or math.huge))
        then
            Wounds.TriggerInfectionDeath(record, zombie, "zombie_infection")
            return true
        end
    end
    local totalOrdInf = 0
    for partId, wound in pairs(body.wounds) do
        if not wound.dressingHealed then
            local infChanged, infFlipped = Internal.UpdateOrdinaryWoundInfection(record, partId, wound, currentHour)
            if infFlipped then discreteChanged = true; alreadyInvalidated = true
            elseif infChanged then microChanged = true end
        end
        if wound.bandaged == true then
            local bDiscrete, bMicro, bDirty = updateBandagedWound(record, body, partId, wound, currentHour)
            if bDiscrete then discreteChanged = true end
            if bMicro then microChanged = true end
            if bDirty then alreadyInvalidated = true end
        elseif body.wounds[partId] and wound.type ~= "fracture" then
            local uDiscrete, uMicro = updateUnbandagedWoundHealing(record, body, partId, wound, currentHour)
            if uDiscrete then discreteChanged = true end
            if uMicro then microChanged = true end
        end
        if body.wounds[partId] then
            local fDiscrete, fMicro = updateFracture(record, body, partId, wound, currentHour)
            if fDiscrete then discreteChanged = true end
            if fMicro then microChanged = true end
        end
        if body.wounds[partId] and not wound.dressingHealed then totalOrdInf = totalOrdInf + (tonumber(wound.woundInfectionLevel) or 0) end
    end
    if updatePassiveBodyRecovery(record, body, health, currentHour) then
        microChanged = true
    end
    if Wounds.WholeBody and Wounds.WholeBody.SetSeverity then
        local sev = totalOrdInf >= 2.0 and Core.Clamp(totalOrdInf / 20.0, 0, 1) or 0
        local _, wbChanged = Wounds.WholeBody.SetSeverity(record, "wound_infection", sev)
        if wbChanged then microChanged = true end
    end
    if body.infection and body.infection.active == true then
        local prevStage, prevActive = body.infection.stage, body.infection.active == true
        if Internal.RefreshInfectionState(record, currentHour, true, zombie) then microChanged = true end
        if body.infection.stage ~= prevStage or (body.infection.active == true) ~= prevActive then
            discreteChanged = true
            alreadyInvalidated = true
        end
    end
    if type(Wounds.UpdatePhysiology) == "function" and Wounds.UpdatePhysiology(record, nil, nil) then
        discreteChanged = true
        alreadyInvalidated = true
    end
    now = tonumber(now) or Core.Now()
    if discreteChanged then
        Wounds.Recalculate(record)
        if not alreadyInvalidated and Wounds.InvalidateProjection then
            Wounds.InvalidateProjection(record, "wound_state_changed", true)
        elseif record.runtime then
            record.runtime.woundSummariesCurrent = true
        end
        record.runtime = record.runtime or {}
        record.runtime.forceSyncEvent = record.runtime.forceSyncEvent or "wound_healed"
        record.runtime.lastWoundDirtyAt = now
        if PNC.Registry and PNC.Registry.MarkDirty then PNC.Registry.MarkDirty(record, "wounds") end
    elseif microChanged then
        record.runtime = record.runtime or {}
        if now - (tonumber(record.runtime.lastWoundDirtyAt) or 0) >= (tonumber(Const.WOUND_DIRTY_FLUSH_MS) or 5000) then
            record.runtime.lastWoundDirtyAt = now
            if PNC.Registry and PNC.Registry.MarkDirty then PNC.Registry.MarkDirty(record, "wounds") end
        end
    end
    if applyBleeding(record, zombie, body, health, now) then microChanged = true end
    if type(Wounds.TryDropBleedingBlood) == "function" then
        Wounds.TryDropBleedingBlood(record, zombie, body, health, now)
    end
    return discreteChanged or microChanged
end

return Wounds
