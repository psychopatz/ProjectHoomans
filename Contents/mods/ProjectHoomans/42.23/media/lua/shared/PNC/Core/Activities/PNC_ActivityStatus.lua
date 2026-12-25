-- Canonical current-activity pipeline for networking and presentation.
-- Providers are ordered so specific runtime ownership wins over generic jobs.
local PC_Util = require "PsychopatzCore/Collections/PC_Util"

PNC = PNC or {}
PNC.ActivityStatus = PNC.ActivityStatus or {}

local Status = PNC.ActivityStatus
local Core = PNC.Core

Status.Providers = Status.Providers or {}
Status.Ordered = Status.Ordered or {}

local function _sortCmp1(a, b)
    if a.priority ~= b.priority then return a.priority > b.priority end
    return a.id < b.id
end

local function rebuildOrder()
    Status.Ordered = {}
    for _, provider in pairs(Status.Providers) do
        Status.Ordered[#Status.Ordered + 1] = provider
    end
    PC_Util.sort(Status.Ordered, _sortCmp1)
end

function Status.Register(id, priority, resolver)
    id = tostring(id or "")
    if id == "" or type(resolver) ~= "function" then
        return false, "INVALID_ACTIVITY_PROVIDER"
    end
    Status.Providers[id] = {
        id = id,
        priority = tonumber(priority) or 0,
        Resolve = resolver,
    }
    rebuildOrder()
    return true, Status.Providers[id]
end

function Status.Unregister(id)
    id = tostring(id or "")
    if not Status.Providers[id] then return false end
    Status.Providers[id] = nil
    rebuildOrder()
    return true
end

function Status.Build(record)
    if not record then return nil end
    for index = 1, #Status.Ordered do
        local ok, information = pcall(
            Status.Ordered[index].Resolve, record)
        if ok and type(information) == "table" then
            information.providerId = Status.Ordered[index].id
            return information
        end
    end
    return nil
end

local function humanize(value)
    value = tostring(value or "")
    value = string.gsub(value, "([a-z])([A-Z])", "%1 %2")
    value = string.gsub(value, "[_%.:]+", " ")
    return value
end

local function activity(id, labelKey, fallback, extra)
    local output = type(extra) == "table" and extra or {}
    output.kind = "activity"
    output.activityId = tostring(id or "")
    output.labelKey = labelKey
    output.fallback = tostring(fallback or humanize(id))
    return output
end

local function behavior(id, fallback, extra)
    local output = activity(
        "job:" .. tostring(id or ""),
        nil,
        fallback or humanize(id),
        extra
    )
    output.kind = "behavior"
    output.behaviorId = tostring(id or "")
    return output
end

local function fullTypeFromItem(item)
    if not item or type(item.getFullType) ~= "function" then return nil end
    local fullType = tostring(item:getFullType() or "")
    return fullType ~= "" and fullType or nil
end

local function supplyItemFullType(record, kind)
    local supply = record.runtime and record.runtime.supply or nil
    local state = supply and supply.byKind and supply.byKind[kind] or nil
    local used = state and state.lastUsedItem or nil
    local candidate = state and state.personalCandidates
        and state.personalCandidates[1] or nil
    local items = record and record.inventory and record.inventory.items
    local function available(fullType)
        fullType = tostring(fullType or "")
        if fullType == "" then return nil end
        if type(items) ~= "table" then return fullType end
        for _, item in pairs(items) do
            if type(item) == "table"
                and tostring(item.type or "") == fullType
            then
                return fullType
            end
        end
        return nil
    end
    return available(used and used.fullType)
        or available(candidate and candidate.fullType)
end

local function worldItemActivity(record)
    local rt = record and record.runtime and record.runtime.worldItem or nil
    if type(rt) ~= "table" then return nil end
    local fullType = tostring(rt.itemFullType or "")
    return {
        action = tostring(rt.action or ""),
        phase = tostring(rt.phase or ""),
        fullType = fullType ~= "" and fullType or nil,
    }
end

local function buildWorkItemDiagnostic(record, operation)
    local service = PNC.WorkItemService
    if not service or type(service.Check) ~= "function" then return nil end
    local report = service.Check(record, operation)
    if type(report) ~= "table"
        or type(report.requirements) ~= "table"
        or #report.requirements < 1
    then
        return nil
    end
    local copy = Core and Core.DeepCopy
    local output = {
        operation = report.operation,
        ok = report.ok == true,
        state = report.state,
        reason = report.reason,
        role = report.role,
        selectedFullType = report.selected
            and report.selected.fullType or nil,
        requirements = copy and copy(report.requirements)
            or report.requirements,
    }
    for index = 1, #report.requirements do
        local requirement = report.requirements[index]
        if not requirement.selected then
            output.role = requirement.role
            output.labelKey = requirement.labelKey
            output.requiredItems = copy and copy(requirement.candidates or {})
                or requirement.candidates or {}
            output.candidates = copy and copy(requirement.candidates or {})
                or requirement.candidates or {}
            output.missingCandidates = copy
                and copy(requirement.candidates or {})
                or requirement.candidates or {}
            break
        end
    end
    if service.Status then
        local lease = service.Status(record, operation)
        output.lease = copy and copy(lease) or lease
    end
    return output
end

local function facilityItem(record, runtime, capability)
    local function selectedItemFullType(kind)
        local selected = tostring(runtime.activityItemFullType or "")
        local itemID = tostring(runtime.activityItemID or "")
        local items = record and record.inventory and record.inventory.items
        local item
        local itemType
        if type(items) == "table" then
            if itemID ~= "" then
                item = items[itemID]
                if type(item) ~= "table" then
                    return supplyItemFullType(record, kind)
                end
                itemType = tostring(item.type or "")
                if itemType ~= "" then selected = itemType end
            elseif selected ~= "" then
                local found = false
                for _, candidate in pairs(items) do
                    if type(candidate) == "table"
                        and tostring(candidate.type or "") == selected
                    then
                        found = true
                        break
                    end
                end
                if not found then selected = "" end
            end
        end
        if selected ~= "" then return selected end
        return supplyItemFullType(record, kind)
    end
    if capability == "food.dine"
        or capability == "survival.eat.inventory"
        or runtime.resourceKind == "personal_food"
    then
        local selected = selectedItemFullType("FOOD")
        if selected ~= "" then
            return selected, "UI_PNC_Action_FoodTarget"
        end
        return supplyItemFullType(record, "FOOD"),
            "UI_PNC_Action_FoodTarget"
    end
    if capability == "survival.drink.inventory"
        or runtime.resourceKind == "personal_drink"
    then
        local selected = selectedItemFullType("HYDRATION")
        if selected ~= "" then
            return selected, "UI_PNC_Action_WaterTarget"
        end
        return supplyItemFullType(record, "HYDRATION"),
            "UI_PNC_Action_WaterTarget"
    end
    if capability == "survival.drink.world"
        or runtime.resourceKind == "world_water"
    then
        local resource = runtime.resource
        return fullTypeFromItem(resource and resource.item),
            "UI_PNC_Action_WaterTarget"
    end
    if capability == "survival.fill.water"
        or runtime.resourceKind == "water_refill"
    then
        local selected = tostring(runtime.activityItemFullType or "")
        if selected ~= "" then
            return selected, "UI_PNC_Action_WaterTarget"
        end
        return nil, "UI_PNC_Action_WaterTarget"
    end
    if capability == "farm.work" then
        local selected = tostring(runtime.activityItemFullType or "")
        if selected ~= "" then return selected, nil end
    end
end

Status.Register("survival_state", 100, function(record)
    if record.alive == false then
        return activity("dead", "UI_PNC_Activity_Dead", "Dead")
    end
    if record.health and record.health.state == "incapacitated" then
        local phase = PNC.Health and type(PNC.Health.ResolveVitalityPhase) == "function"
            and PNC.Health.ResolveVitalityPhase(record)
            or tostring(record.health.vitalityPhase or "fresh")
        if phase == "mauled" then
            return activity("incapacitated", "UI_PNC_Activity_BeingMauled", "Being Mauled!")
        elseif phase == "critical" then
            return activity("incapacitated", "UI_PNC_Activity_Dying", "Dying")
        elseif phase == "fading" then
            return activity("incapacitated", "UI_PNC_Activity_BleedingOut", "Bleeding Out")
        elseif phase == "stabilized" then
            return activity("incapacitated", "UI_PNC_Activity_Stabilized", "Stabilized")
        end
        return activity("incapacitated", "UI_PNC_Activity_Downed", "Downed")
    end
end)

Status.Register("combat", 90, function(record)
    local runtime = record.runtime or {}
    local treatment = runtime.selfTreatment
    local target = runtime.target
    if treatment and treatment.phase == "bandaging" then
        -- Bandaging is an active tactical owner. The combat lease can be a
        -- stale presentation hold from the attack that preceded treatment.
        return nil
    end
    local attackActive = runtime.attackAction ~= nil
        and Core.Now() < (tonumber(runtime.attackAction.finishAt) or 0)
    if attackActive then
        if tostring(runtime.attackAction.attackType or "") == "reload" then
            local act = runtime.attackAction
            return activity("reloading", "UI_PNC_Activity_Reloading", "Reloading", {
                reloadCurrent = tonumber(act.reloadCurrentCount) or 0,
                reloadTarget = tonumber(act.reloadTargetCount) or tonumber(act.magazineCapacity) or 0,
                reloadCapacity = tonumber(act.magazineCapacity) or 0,
                reloadProgress = tonumber(act.reloadProgress) or 0,
                reloadIncremental = act.reloadIncremental == true,
            })
        end
        return activity("combat", "UI_PNC_Activity_Fighting", "Fighting")
    end
    -- A selected target, a recent damage lease, or a threat-guard scan is
    -- not proof that an attack has started. Keep the target visible as an
    -- engagement state so the nameplate cannot claim Fighting while the
    -- combat pump is still approaching, blocked, or has no valid action.
    -- Stamina recovery emotes (*Catching my breath*, *Breathing heavily*, etc.)
    -- are owned solely by snapshot.staminaRecovery -> NameplatePresentation.RecoveryStatus.
    if type(target) == "table"
        and tostring(target.kind or "") ~= ""
    then
        local threatGuard = runtime.threatGuard
        local retreatState = runtime.combatRetreat
        if (threatGuard and threatGuard.phase == "alerted")
            or target.alertOnly == true
        then
            return activity("alerted", "UI_PNC_Activity_Alerted", "Alerted", {
                targetKind = tostring(target.kind),
            })
        end
        if runtime.retreatMode == true
            or (retreatState and (retreatState.phase == "retreat" or retreatState.phase == "strafe"))
        then
            if retreatState and retreatState.herdPhase == "pull" then
                return activity("pulling_horde", "UI_PNC_Activity_PullingHorde", "Pulling Horde", {
                    targetKind = tostring(target.kind),
                })
            end
            return activity("repositioning", "UI_PNC_Activity_Repositioning", "Repositioning", {
                targetKind = tostring(target.kind),
            })
        end
        return activity("engaging", nil, "Engaging", {
            targetKind = tostring(target.kind),
        })
    end
end)

Status.Register("medical_care", 86, function(record)
    local mc = record and record.runtime and record.runtime.medicalCare or nil
    if type(mc) ~= "table" then return nil end
    local phase = tostring(mc.phase or "")
    if phase ~= "treating" and phase ~= "traveling" then return nil end
    local patientName = "ally"
    if mc.patientKind == "player" then
        patientName = "player"
    elseif mc.patientId ~= nil and PNC.Registry and PNC.Registry.Get then
        local pat = PNC.Registry.Get(mc.patientId)
        if type(pat) == "table" then
            patientName = tostring(pat.displayName or pat.name or pat.fullName or "ally")
        end
    end
    local label = phase == "treating"
        and ("Bandaging " .. patientName)
        or ("Going to bandage " .. patientName)
    return activity("medical_care", nil, label, {
        phase = phase == "traveling" and "TRAVELLING" or nil,
        activityItemFullType = mc.bandageType,
        activityItemLabel = mc.bandageName,
    })
end)

Status.Register("treatment", 85, function(record)
    local treatment = PNC.BehaviorTreatment
        and PNC.BehaviorTreatment.BuildSnapshot
        and PNC.BehaviorTreatment.BuildSnapshot(record) or nil
    local phase = tostring(treatment and treatment.phase or "")
    if phase ~= "" and phase ~= "idle" and phase ~= "complete" then
        return {
            kind = "treatment",
            phase = phase,
            activityItemFullType = treatment.bandageType,
            activityItemLabel = treatment.bandageName,
        }
    end
end)

Status.Register("social_handover", 83, function(record)
    local rt = record and record.runtime or nil
    local scene = rt and rt.animationScene or nil
    if type(scene) ~= "table" then return nil end
    local sid = tostring(scene.id or "")
    if sid ~= "social.item_share_give" and sid ~= "social.item_share_receive" then
        return nil
    end
    local props = rt.sceneActionProps
    local itemFT = type(props) == "table" and (props.secondary or props.primary) or nil
    return activity("item_share", nil,
        sid == "social.item_share_give" and "Giving Item" or "Receiving Item", {
            activityItemFullType = itemFT,
        })
end)

Status.Register("facility_activity", 80, function(record)
    local runtime = record.runtime and record.runtime.facilityActivity or nil
    if not runtime then return nil end
    local capability = tostring(runtime.capability or "")
    local definition = PNC.FacilityJobDefinitions
        and PNC.FacilityJobDefinitions.Get(capability) or nil
    local facility = runtime.facilityId and PNC.SettlementRepository
        and PNC.SettlementRepository.GetFacility(runtime.facilityId) or nil
    local itemFullType, itemLabelKey = facilityItem(
        record, runtime, capability)
    return activity("facility:" .. capability,
        definition and definition.activityLabelKey,
        definition and definition.activityText
            or capability ~= "" and humanize(capability)
            or humanize(record.activeJob or capability), {
            capability = capability,
            phase = tostring(runtime.phase or ""),
            facilityId = runtime.facilityId,
            facilityDefinitionId = facility and facility.definitionId or nil,
            resourceKind = tostring(runtime.resourceKind or "") ~= ""
                and runtime.resourceKind
                or runtime.resource
                and (runtime.resource.resourceKind
                    or runtime.resource.detectorId
                    or runtime.resource.kind),
            activityItemID = runtime.activityItemID,
            activityItemFullType = itemFullType,
            activityItemLabelKey = itemLabelKey,
            activityConsumptionMode = runtime.activityConsumptionMode,
        })
end)

Status.Register("world_item", 78, function(record)
    local wi = worldItemActivity(record)
    if not wi then return nil end
    local isRip = wi.action == "rip_bandage"
    return activity(
        isRip and "world_item:rip_bandage" or "world_item:grab",
        isRip and "UI_PNC_Activity_RippingBandage" or "UI_PNC_Activity_Scavenging",
        isRip and "Ripping Bandage" or "Scavenging",
        {
            phase = wi.phase,
            activityItemFullType = wi.fullType,
        }
    )
end)

Status.Register("work_and_home", 70, function(record)
    return PNC.WorkService and PNC.WorkService.BuildActionInformation
        and PNC.WorkService.BuildActionInformation(record) or nil
end)

Status.Register("current_job", 10, function(record)
    local runtime = record.runtime or {}
    if runtime.vehiclePassenger and runtime.vehiclePassenger.active == true then
        return activity("vehicle_passenger",
            "UI_PNC_Activity_InVehicle", "In Vehicle")
    end
    local current = tostring(record.activeBehavior
        or record.activeJob or record.orderSpec and record.orderSpec.kind or "")
    if current == "" then return nil end
    if current == "facility_activity" then return nil end
    if current == "FacilityActivity" then
        local order = record.orderSpec or {}
        local facilityRuntime = runtime.facilityActivity
        if not facilityRuntime then return nil end
        local capability = tostring(facilityRuntime.capability or "")
        if capability ~= "" then
            local definition = PNC.FacilityJobDefinitions
                and PNC.FacilityJobDefinitions.Get(capability) or nil
            local facilityId = facilityRuntime.facilityId
            local facility = facilityId and PNC.SettlementRepository
                and PNC.SettlementRepository.GetFacility(facilityId) or nil
            local itemFullType, itemLabelKey = facilityItem(
                record, facilityRuntime, capability)
            return activity("facility:" .. capability,
                definition and definition.activityLabelKey,
                definition and definition.activityText
                    or humanize(capability), {
                    capability = capability,
                    phase = tostring(facilityRuntime.phase or ""),
                    facilityId = facilityId,
                    facilityDefinitionId = facility
                        and facility.definitionId or nil,
                    resourceKind = tostring(facilityRuntime.resourceKind or "")
                        ~= "" and facilityRuntime.resourceKind
                        or facilityRuntime.resource
                        and (facilityRuntime.resource.resourceKind
                            or facilityRuntime.resource.detectorId
                            or facilityRuntime.resource.kind),
                    activityItemID = facilityRuntime.activityItemID,
                    activityItemFullType = itemFullType,
                    activityItemLabelKey = itemLabelKey,
                    activityConsumptionMode = facilityRuntime.activityConsumptionMode
                        or order.activityConsumptionMode,
                })
        end
    end
    local information = {
        job = tostring(record.activeJob or ""),
        behavior = tostring(record.activeBehavior or ""),
        orderKind = tostring(record.orderSpec and record.orderSpec.kind or ""),
    }
    local worldItem = worldItemActivity(record)
    if worldItem
        or tostring(record.activeBehavior or "") == "RipClothing"
        or tostring(record.activeBehavior or "") == "ScavengeItem"
        or tostring(record.activeJob or "") == "Scavenge"
        or tostring(record.orderSpec and record.orderSpec.kind or "")
            == tostring(PNC.Const and PNC.Const.ORDER_SCAVENGE or "scavenge")
    then
        if worldItem then
            information.phase = worldItem.phase
            information.activityItemFullType = worldItem.fullType
        end
    end
    local fishing = runtime.fishing
    if fishing and information.orderKind == "fishing" then
        local workPoints = tonumber(fishing.workPoints) or 0
        local requiredWorkPoints = tonumber(fishing.requiredWorkPoints) or 0
        information.phase = tostring(fishing.phase or "")
        information.activityItemFullType = fishing.activityItemFullType
        information.activityItemID = fishing.activityItemID
        information.recordPrimaryID = fishing.recordPrimaryID
        information.waitingFor = fishing.waitingFor
        information.waitingReason = fishing.waitingReason
        information.workPoints = workPoints
        information.requiredWorkPoints = requiredWorkPoints
        information.percent = requiredWorkPoints > 0
            and math.floor(math.max(0, math.min(100,
                (workPoints / requiredWorkPoints) * 100)) + 0.5) or 0
        information.attemptIndex = tonumber(fishing.attemptIndex) or 0
        information.catches = tonumber(fishing.catches) or 0
        information.lastChance = fishing.lastAttemptChance
        information.lastRoll = fishing.lastAttemptRoll
        information.lastSuccess = fishing.lastAttemptSuccess
        information.lastReason = fishing.lastReason
        information.lastFailureReason = fishing.lastFailureReason
        information.lastCatchItemType = fishing.lastCatchItemType
        information.lastCatchAt = fishing.lastCatchAt
        information.lastCatchAttemptIndex = fishing.lastCatchAttemptIndex
        information.leaseOwner = fishing.leaseOwner
        information.leasePriority = fishing.leasePriority
        information.animationScene = fishing.animationScene
        information.animationRequest = fishing.animationRequest
        information.animationReason = fishing.animationReason
        information.actionPropAttach = fishing.actionPropAttach
        information.toolReady = fishing.toolReady == true
        information.executionMode = fishing.executionMode
        information.workItemDiagnostic = buildWorkItemDiagnostic(
            record, "FISHING")
    end
    local lumber = runtime.lumber
    if tostring(record.activeJob or "") == "Lumber" and lumber then
        information.phase = tostring(lumber.phase or "")
        information.activityItemFullType = lumber.activityItemFullType
            or lumber.tool and lumber.tool.selectedFullType
        information.waitingFor = lumber.waitingFor
        information.waitingReason = lumber.waitingReason
        information.toolDiagnostic = Core and Core.DeepCopy
            and Core.DeepCopy(lumber.tool) or nil
        information.workItemDiagnostic = buildWorkItemDiagnostic(
            record, "LUMBER")
    end
    return behavior(current, humanize(current), information)
end)

return Status
