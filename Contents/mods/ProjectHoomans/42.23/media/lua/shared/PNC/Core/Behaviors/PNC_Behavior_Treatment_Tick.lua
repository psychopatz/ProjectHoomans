-- Treatment behavior tick coordinator.

PNC = PNC or {}
PNC.BehaviorTreatment = PNC.BehaviorTreatment or {}

local Behavior = PNC.BehaviorTreatment
local H = Behavior.Internal and Behavior.Internal.Tick
if type(H) ~= "table" then return Behavior end

local Core = H.Core
local Const = H.Const
local Perception = H.Perception
local Animation = H.Animation
local MoveIntent = H.MoveIntent
local CombatTactics = H.CombatTactics
local ensureState = H.ensureState
local findThreat = H.findThreat
local insideSafetyRadius = H.insideSafetyRadius
local clearAction = H.clearAction
local yieldToCombat = H.yieldToCombat
local startBandage = H.startBandage
local tickAbstract = H.tickAbstract
local requiresMedicalItem = H.requiresMedicalItem

local function returnRecoveredItems(record, zombie, itemsToAdd)
    local treatment = PNC.Treatment
    if treatment and type(treatment.DisposeRemovedDressing) == "function" then
        for _, fullType in ipairs(itemsToAdd) do
            if type(fullType) == "string" and fullType ~= "" and fullType ~= "PNC.AbstractMedical" then
                treatment.DisposeRemovedDressing(record, fullType, zombie)
            end
        end
        return
    end
    local inventory = PNC.Inventory
    if not inventory or not inventory.AddItems then return end
    local specs = {}
    for _, fullType in ipairs(itemsToAdd) do
        if type(fullType) == "string" and fullType ~= "" and fullType ~= "PNC.AbstractMedical" then
            specs[#specs + 1] = { type = fullType, stack = 1 }
        end
    end
    if #specs == 0 then return end
    local ok, _, ids = inventory.AddItems(record, specs, "root", "removed_healed_dressing")
    if ok and ids and zombie and inventory.MaterializeItem then
        for _, itemId in ipairs(ids) do inventory.MaterializeItem(record, zombie, itemId) end
    end
end

local AI_FAST_RIP_DURATION_MS = 1600
local AI_FAST_RIP_COOLDOWN_MS = 15000

local function isPlayerOwnedRecord(Treatment, record)
    if type(record) ~= "table" then return false end
    if Treatment and type(Treatment.IsPlayerOwnedNPC) == "function" then
        return Treatment.IsPlayerOwnedNPC(record) == true
    end
    return record.recruited == true
        or record.colonyOwned == true
        or (record.ownerUsername ~= nil and tostring(record.ownerUsername) ~= "")
        or record.ownerOnlineID ~= nil
end

local function synthesizeAiRippedSheets(record, zombie)
    local inv = PNC.Inventory
    if not inv then return false end
    local specs = { { type = "Base.RippedSheets", stack = 2 } }
    if type(inv.AddItemsAndSync) == "function" then
        local ok = inv.AddItemsAndSync(record, zombie, specs, "root", "ai_fast_rip_bandage")
        return ok == true
    end
    if type(inv.AddItems) == "function" then
        local ok = inv.AddItems(record, specs, "root", "ai_fast_rip_bandage")
        return ok == true
    end
    return false
end

local function removeHealedDressing(Wounds, Treatment, record, zombie, healedPart, healedKind, now, state)
    local removeFn = healedKind == "splint" and Wounds.RemoveSplint or Wounds.RemoveBandage
    if type(removeFn) ~= "function" then return false end
    local ok, reason, itemA, itemB = removeFn(record, healedPart)
    if not ok then return false end
    if not Treatment.RequiresNPCMedicalItem or Treatment.RequiresNPCMedicalItem(record) then
        returnRecoveredItems(record, zombie, { itemA, itemB })
    end
    state.retryAt = now + 750
    state.lastResult = reason
    record.runtime.forceSyncEvent = reason
    if PNC.Network and PNC.Network.BroadcastRecord then PNC.Network.BroadcastRecord(record, reason) end
    return true
end

function Behavior.Tick(record, zombie, now)
    local Wounds = PNC.NPCWounds
    local Treatment = PNC.Treatment
    local state
    local partId, healedPart, healedKind
    local threat
    local groupAlert
    local safetyRadius
    local baseSafetyRadius
    local applied
    local label
    if not record or record.alive == false or not Wounds
        or not Wounds.FindTreatableWound or not Treatment
    then
        return false
    end
    local canExtract = Treatment.CanNPCExtractForeignBody
        and Treatment.CanNPCExtractForeignBody(record) == true
    partId = Wounds.FindTreatableWound(record, { canExtractForeign = canExtract })
    state = ensureState(record)
    now = tonumber(now) or Core.Now()
    -- Yield cleanly if another medic is already actively treating this NPC so
    -- self-treatment and MedicalCare never compete for the same bump pose.
    if record.runtime and record.runtime.receivingMedicalCareBy ~= nil then
        local untilAt = tonumber(record.runtime.receivingMedicalCareUntil) or 0
        if untilAt == 0 or now <= untilAt then
            if state.phase == "bandaging" or state.phase == "ai_ripping" then
                clearAction(record, zombie, "receiving_medical_care")
            end
            return false
        end
    end
    if not partId then
        if Wounds.FindRemovableHealedDressing then
            healedPart, _, healedKind = Wounds.FindRemovableHealedDressing(record)
        end
        if not healedPart then
            if state.phase ~= "idle" then
                clearAction(record, zombie, "no_treatable_wound")
            end
            return false
        end
    end
    if not partId and healedPart and (record.presenceState ~= Const.PRESENCE_LIVE or not zombie) then
        if now < (tonumber(state.retryAt) or 0) then return false end
        return removeHealedDressing(Wounds, Treatment, record, nil, healedPart, healedKind, now, state)
    end
    if record.presenceState ~= Const.PRESENCE_LIVE or not zombie then
        return tickAbstract(record, now, partId)
    end
    local onFire = zombie.isOnFire and zombie:isOnFire() == true or false
    local bodySquare = zombie.getSquare and zombie:getSquare() or nil
    local onHazardFire = PNC.BehaviorFireSafety
        and PNC.BehaviorFireSafety.IsHazardFireSquare
        and PNC.BehaviorFireSafety.IsHazardFireSquare(bodySquare) == true
        or false
    if onFire or onHazardFire then
        if state.phase ~= "idle" then
            clearAction(record, zombie, "fire_hazard")
        end
        return false
    end
    local activeTreatmentStep = state.phase == "bandaging" or state.phase == "ai_ripping"
    local missingBandage = false
    local playerOwned = false
    if not activeTreatmentStep then
        local nextPlan = partId and Treatment.ResolveNextAction
            and Treatment.ResolveNextAction(record, record, partId) or nil
        local hasNonBandageStep = nextPlan ~= nil and nextPlan.action ~= nil and nextPlan.action ~= "bandage"
        missingBandage = partId and not hasNonBandageStep
            and requiresMedicalItem(Treatment, record)
            and not Treatment.HasNPCBandage(record)
            and not (Treatment.GetNPCSplintPlan and Treatment.GetNPCSplintPlan(record, partId))
        playerOwned = isPlayerOwnedRecord(Treatment, record)
        if missingBandage and playerOwned then
            local supplyRetryAt = tonumber(state.nextBandageSupplyCheckAt) or 0
            if now >= supplyRetryAt or now < (supplyRetryAt - 30000) then
                state.nextBandageSupplyCheckAt = now + (tonumber(Const.SELF_BANDAGE_RETRY_MS) or 5000)
                if PNC.NeedSupplyBridge and PNC.NeedSupplyBridge.EnsureMedical then
                    PNC.NeedSupplyBridge.EnsureMedical(record, "BANDAGE", partId, false)
                end
                if PNC.ProvisionScheduler and PNC.ProvisionScheduler.MarkDirty then
                    PNC.ProvisionScheduler.MarkDirty(record, "bandage", 0)
                end
                local orderKind = tostring(record.orderSpec and record.orderSpec.kind or "")
                local travelKind = tostring(Const.ORDER_TRAVEL or "travel")
                local activeLease = PNC.TaskLeaseService and type(PNC.TaskLeaseService.ForNPC) == "function"
                    and PNC.TaskLeaseService.ForNPC(record.id) or nil
                local busyWithMedicalOrWorldItem = activeLease ~= nil
                    and (activeLease.sourceDomain == "medical" or activeLease.sourceDomain == "world_item")
                if orderKind ~= travelKind
                    and not busyWithMedicalOrWorldItem
                    and PNC.WorldItemService and PNC.WorldItemService.RequestBandageRip
                then
                    PNC.WorldItemService.RequestBandageRip(record, {
                        urgent = true,
                        radius = 5,
                        maxSquares = 48,
                        maxSources = 16,
                        maxItems = 48,
                        maxTimeMs = 2,
                        cooldownMs = 10000,
                        targetCount = 1,
                        source = "wounded_no_bandage",
                    })
                end
            end
            if state.phase ~= "idle" then
                clearAction(record, zombie, "missing_bandage")
            end
            return false
        end
    end

    safetyRadius = tonumber(Const.NPC_ZOMBIE_DEFENSE_RADIUS)
        or tonumber(Const.SELF_BANDAGE_INTERRUPT_RADIUS)
        or 2.2
    baseSafetyRadius = safetyRadius
    local hpCur = tonumber(record.health and record.health.current)
    local hpMax = tonumber(record.health and record.health.max) or 100
    local criticalWoundFocus = hpCur ~= nil and hpMax > 0 and (hpCur / hpMax) <= 0.35
    if Perception and Perception.FindNPCGroupAlert then
        groupAlert = Perception.FindNPCGroupAlert(
            record,
            tonumber(Const.NPC_GROUP_ALERT_RADIUS) or safetyRadius,
            true
        )
        if groupAlert then
            local alertRadius = tonumber(groupAlert.alertRadius)
                or tonumber(Const.NPC_GROUP_ALERT_RADIUS)
                or safetyRadius
            -- Distant zombie group alerts from teammates across the yard must
            -- not abort a wounded NPC who is safely behind cover bandaging.
            -- Keep full group-alert radius for hostile humans/players.
            if tostring(groupAlert.kind or "") == "zombie" then
                local zombieAlertCap = criticalWoundFocus
                    and math.max(baseSafetyRadius, 3.0)
                    or math.max(baseSafetyRadius, 4.0)
                alertRadius = math.min(alertRadius, zombieAlertCap)
                if not insideSafetyRadius(groupAlert, alertRadius) then
                    groupAlert = nil
                end
            end
            if groupAlert then
                safetyRadius = math.max(safetyRadius, alertRadius)
            end
        end
    end
    threat = Perception and Perception.ResolveRecentAttacker
        and Perception.ResolveRecentAttacker(record, now) or nil
    if not insideSafetyRadius(threat, baseSafetyRadius) then
        threat = nil
    end
    if not threat and Perception and Perception.FindImmediateZombieThreat then
        threat = Perception.FindImmediateZombieThreat(
            record,
            baseSafetyRadius
        )
    end
    if not threat then
        threat = findThreat(record, baseSafetyRadius)
    end
    if not threat then
        threat = groupAlert
    end
    if state.phase == "ai_ripping" then
        if insideSafetyRadius(threat, safetyRadius) then
            if record.health and record.health.state == "incapacitated" then
                clearAction(record, zombie, "threat_nearby")
                return false
            end
            return yieldToCombat(record, zombie, threat, now)
        end
        record.activeBehavior = "RipBandage"
        if MoveIntent and MoveIntent.Hold then
            MoveIntent.Hold(record, "self_bandage")
        end
        if Animation and Animation.MaintainBump then
            Animation.MaintainBump(zombie, record, "RipSheets", state.finishAt)
        end
        if now < (tonumber(state.finishAt) or 0) then return true end
        if zombie and Animation and Animation.FinishBump then
            Animation.FinishBump(zombie, true)
        end
        local crafted = synthesizeAiRippedSheets(record, zombie)
        state.phase = "idle"
        state.partId = nil
        state.finishAt = 0
        state.nextAiRipAt = now + AI_FAST_RIP_COOLDOWN_MS
        state.retryAt = now + 250
        state.lastResult = crafted and "ai_fast_ripped" or "ai_fast_rip_failed"
        record.runtime.tacticalState = nil
        if crafted then
            record.runtime.forceSyncEvent = "world_item_ripped"
        end
        return true
    end

    if missingBandage and not playerOwned then
        if insideSafetyRadius(threat, safetyRadius) then
            if record.health and record.health.state == "incapacitated" then
                return false
            end
            return yieldToCombat(record, zombie, threat, now)
        end
        if now < (tonumber(state.nextAiRipAt) or 0) then
            return false
        end
        state.phase = "ai_ripping"
        state.partId = partId
        state.startedAt = now
        state.finishAt = now + AI_FAST_RIP_DURATION_MS
        state.interruptedReason = nil
        record.activeBehavior = "RipBandage"
        record.runtime.tacticalState = "self_bandage"
        record.runtime.inCombatUntil = 0
        if MoveIntent and MoveIntent.Hold then
            MoveIntent.Hold(record, "self_bandage")
        end
        if zombie and Animation and Animation.PlayBump then
            Animation.PlayBump(zombie, record, "RipSheets", {
                leaseUntil = state.finishAt,
            })
        end
        return true
    end

    if state.phase == "bandaging" then
        if insideSafetyRadius(threat, safetyRadius) then
            if record.health and record.health.state == "incapacitated" then
                clearAction(record, zombie, "threat_nearby")
                return false
            end
            return yieldToCombat(record, zombie, threat, now)
        end
        record.activeBehavior = "SelfBandage"
        if MoveIntent and MoveIntent.Hold then
            MoveIntent.Hold(record, "self_bandage")
        end
        if Animation and Animation.MaintainBump then
            Animation.MaintainBump(
                zombie,
                record,
                Behavior.ResolveBandageAnimation(state.partId),
                state.finishAt
            )
        end
        if now < (tonumber(state.finishAt) or 0) then return true end
        local usingSplint = state.useSplint
        local actKind = tostring(state.treatmentAction or (usingSplint and "splint" or "bandage"))
        if actKind ~= "bandage" and Treatment.ExecuteResolvedAction then
            applied, label = Treatment.ExecuteResolvedAction(record, record, state.partId, state.treatmentPlan)
        elseif usingSplint then
            applied, label = Treatment.TryNPCSplint(record, state.partId)
        else
            applied, label = Treatment.TryNPCBandage(record, state.partId, { bandageType = state.bandageType })
        end
        if zombie and Animation and Animation.FinishBump then
            Animation.FinishBump(zombie, true)
        end
        state.phase = "idle"
        state.partId = nil
        state.bandageType = nil
        state.useSplint = nil
        state.treatmentAction = nil
        state.treatmentPlan = nil
        state.bandageName = nil
        state.finishAt = 0
        -- Continue promptly to the next step (e.g. extract bullet -> stitch -> bandage).
        state.retryAt = now + (applied and 350
            or (tonumber(Const.SELF_BANDAGE_RETRY_MS) or 5000))
        state.lastResult = applied and tostring(label or (usingSplint and "splinted" or "bandaged")) or tostring(label or "failed")
        record.runtime.tacticalState = nil
        if applied then
            record.runtime.forceSyncEvent = actKind == "bandage" and "self_bandaged" or tostring(label or actKind)
        end
        return true
    end

    if insideSafetyRadius(threat, safetyRadius) then
        if record.health and record.health.state == "incapacitated" then
            return false
        end
        return yieldToCombat(record, zombie, threat, now)
    end
    if state.phase == "retreat"
        and CombatTactics
        and CombatTactics.ClearRetreatState
    then
        CombatTactics.ClearRetreatState(record)
        state.phase = "idle"
        record.runtime.tacticalState = nil
    end
    if now < (tonumber(state.retryAt) or 0) then return false end
    if not partId and healedPart then
        return removeHealedDressing(Wounds, Treatment, record, zombie, healedPart, healedKind, now, state)
    end
    return startBandage(record, zombie, partId, now)
end

return Behavior
