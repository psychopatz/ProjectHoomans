if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

local Tasking = PNC.Tasking
local Priority = PNC.TaskPriority
local Leases = PNC.TaskLeaseService
local ScalingDiagnostics = PNC.PerformanceScalingDiagnostics
local ActorControl = PNC.ActorControl
local H = Tasking.Internal

local EMERGENCY_DOMAINS = {
    reaction = 1,
    medical_care = 2,
    NeedFacility = 3,
}

local LOW_BAND_ONLY_DOMAINS = {
    autonomy = true,
}

local BASE_ONLY_DOMAINS = {
    work = true,
    farming = true,
    fishing = true,
    lumber = true,
    corpse_haul = true,
}

local function hasAnyEntry(tbl)
    if type(tbl) ~= "table" then return false end
    for _ in pairs(tbl) do return true end
    return false
end

local function hasAnyBaseOrWork(record)
    local settleRepo = PNC.SettlementRepository
    local workRepo = PNC.WorkRepository
    -- If neither repository is loaded (isolated unit test), do not gate.
    if not settleRepo and not workRepo then return true end
    if settleRepo and type(settleRepo.State) == "table" then
        if hasAnyEntry(settleRepo.State.bases)
            or hasAnyEntry(settleRepo.State.facilities)
        then
            return true
        end
    end
    if workRepo and type(workRepo.State) == "table"
        and hasAnyEntry(workRepo.State.byId)
    then
        return true
    end
    if type(record) == "table" and type(record.orderSpec) == "table" then
        local kind = string.lower(tostring(record.orderSpec.kind or ""))
        if kind == "camp" or kind == "work" then return true end
    end
    return false
end

H._compareCandidateIntents = function(a, b)
    return Priority.Compare(a, b) > 0
end

local IMMEDIATE_INVALIDATE_CAUSES = {
    FACILITY_SLOT_RELEASED = true,
    FACILITY_DESTROYED = true,
    TASK_EXECUTOR_INVALID = true,
    TASK_STALLED_RECOVERED = true,
    MEDICAL_CARE_REQUESTED = true,
    MEDICAL_CARE_CANCELLED = true,
    NEED_STATE_CHANGED = true,
    ORDER_CHANGED = true,
    WORK_POLICY_CHANGED = true,
    SHOCKING_EVENT = true,
}

local function decisionStateSignature(record, current)
    local rt = record and record.runtime or nil
    local health = record and record.health or nil
    local inv = record and record.inventory or nil
    local order = record and record.orderSpec or nil
    local medSvc = PNC.MedicalCareService
    local medRev = 0
    if medSvc then
        if medSvc.Revision ~= nil then
            medRev = tonumber(medSvc.Revision) or 0
        elseif type(medSvc.List) == "function" then
            local tasks = medSvc.List(false)
            medRev = type(tasks) == "table" and #tasks or 0
        end
    end
    local workRepo = PNC.WorkRepository
    local workRev = workRepo and tonumber(workRepo.Revision or workRepo.State and workRepo.State.revision) or 0
    local reactProvider = (Tasking.Providers and Tasking.Providers.reaction)
        or PNC.ShockingReactionTaskProvider
        or Tasking.ShockingReaction
    local reactOffers = reactProvider and reactProvider.OffersByNPC or nil
    local reactOffer = reactOffers and record and record.id ~= nil and reactOffers[tostring(record.id)] or nil
    local reactId = reactOffer and reactOffer.reaction and tostring(reactOffer.reaction.id or "") or ""
    local cellX = math.floor((tonumber(record and record.x) or 0) / 16)
    local cellY = math.floor((tonumber(record and record.y) or 0) / 16)
    return tostring(current and current.leaseId or "")
        .. "|" .. tostring(record and record.recordRevision or 0)
        .. "|" .. tostring(health and health.state or "")
        .. "|" .. tostring(health and health.woundRevision or 0)
        .. "|" .. tostring(inv and inv.revision or 0)
        .. "|" .. tostring(rt and rt.target ~= nil and 1 or 0)
        .. "|" .. tostring(rt and rt.workOrderId or "")
        .. "|" .. tostring(order and order.kind or "")
        .. "|" .. tostring(cellX) .. ":" .. tostring(cellY)
        .. "|" .. tostring(medRev)
        .. "|" .. tostring(workRev)
        .. "|" .. reactId
end

local cachedDomainList = nil
local cachedDomainCount = -1
local cachedProvidersRef = nil

local function compareStringAsc(a, b)
    local ra = EMERGENCY_DOMAINS[a] or 100
    local rb = EMERGENCY_DOMAINS[b] or 100
    if ra ~= rb then return ra < rb end
    return tostring(a) < tostring(b)
end

local function sortedProviderDomains(providers)
    local count = 0
    for _ in pairs(providers) do count = count + 1 end
    if cachedDomainList and cachedProvidersRef == providers
        and cachedDomainCount == count
    then
        return cachedDomainList
    end
    local domains = {}
    for domain in pairs(providers) do
        domains[#domains + 1] = domain
    end
    PC_Util.sort(domains, compareStringAsc)
    cachedDomainList = domains
    cachedDomainCount = count
    cachedProvidersRef = providers
    return domains
end

function H.Collect(record)
    local candidates = {}
    local failures = {}
    local hasEmergencyCandidate = false
    local baseOrWorkActive = hasAnyBaseOrWork(record)
    local maximum = math.max(1, math.floor(tonumber(
        Tasking.MAX_CANDIDATES_PER_PROVIDER) or 64))
    local npcContextSvc = Tasking.NPCContext
    local npcContext = npcContextSvc
        and type(npcContextSvc.BeginEvaluation) == "function"
        and npcContextSvc.BeginEvaluation(record) or nil
    if ScalingDiagnostics then
        ScalingDiagnostics.Increment("NPCDecisions.CandidateBuilds")
    end
    local orderedDomains = sortedProviderDomains(Tasking.Providers)
    for dIdx = 1, #orderedDomains do
        local domain = orderedDomains[dIdx]
        local provider = Tasking.Providers[domain]
        if not (hasEmergencyCandidate and LOW_BAND_ONLY_DOMAINS[domain])
            and not (not baseOrWorkActive and BASE_ONLY_DOMAINS[domain])
        then
            local provTimerName, provTimerStart
            if ScalingDiagnostics and ScalingDiagnostics.Enabled == true then
                provTimerName, provTimerStart = ScalingDiagnostics.BeginTiming(
                    "Tasking.Provider." .. tostring(domain))
            end
            local context = { npcId = record.id, domain = domain }
            local ok, values, callbackError = H.SafeCall(
                "provider_get_candidates", provider.GetCandidates, context,
                record.id, npcContext)
            if not ok then
                failures[#failures + 1] = { domain = domain,
                    error = callbackError }
            end
            local providerCount = 0
            for _, value in ipairs(ok and type(values) == "table" and values
                or {}) do
                if providerCount >= maximum then
                    Tasking.Diagnostics.counters.candidateTruncations =
                        Tasking.Diagnostics.counters.candidateTruncations + 1
                    break
                end
                providerCount = providerCount + 1
                local intent = PNC.TaskIntent.Normalize(value)
                if intent then
                    local validOK, valid = H.SafeCall("provider_validate",
                        provider.Validate, context, intent)
                    if validOK and valid == true then
                        candidates[#candidates + 1] = intent
                        if intent.precedence == "HARD_EMERGENCY"
                            or intent.precedence == "SURVIVAL_CRITICAL"
                        then
                            hasEmergencyCandidate = true
                        end
                    elseif not validOK then
                        failures[#failures + 1] = { domain = domain,
                            error = "VALIDATE_CALLBACK_FAILED" }
                    end
                end
            end
            if provTimerName then
                ScalingDiagnostics.EndTiming(provTimerName, provTimerStart, record.id)
            end
        end
    end
    if npcContextSvc and type(npcContextSvc.EndEvaluation) == "function" then
        npcContextSvc.EndEvaluation(record)
    end
    local coreUtil = PsychopatzCore and PsychopatzCore.Util or nil
    if #candidates > 1 then
        if coreUtil and type(coreUtil.sort) == "function" then
            coreUtil.sort(candidates, H._compareCandidateIntents)
        else
            PC_Util.sort(candidates, H._compareCandidateIntents)
        end
    end
    return candidates, failures
end

function H.StopLease(lease, reason)
    local requested, state = Leases.RequestCancellation(lease.leaseId, reason)
    if not requested or state == "CANCELLATION_DEFERRED" then
        return requested, state
    end
    local provider = Tasking.Providers[lease.sourceDomain]
    local providerOK, providerResult, providerReason = true, true, nil
    if provider and provider.Cancel then
        providerOK, providerResult, providerReason = H.SafeCall(
            "provider_cancel", provider.Cancel, {
                npcId = lease.npcId, leaseId = lease.leaseId,
                domain = lease.sourceDomain,
            }, lease, reason)
    end
    -- A provider can fail after setting the lease to CANCELLING. Give the
    -- facility owner one last chance to clear an activity that still points
    -- at this lease before releasing the lease itself.
    local cleanupOK = providerOK and providerResult ~= false
    if not cleanupOK
        and PNC.Registry and PNC.Registry.Get
        and PNC.FacilityJobs and PNC.FacilityJobs.Stop
    then
        local record = PNC.Registry.Get(lease.npcId)
        local activity = record and record.runtime
            and record.runtime.facilityActivity or nil
        if activity and tostring(activity.taskLeaseId or "")
            == tostring(lease.leaseId)
        then
            local fallbackOK, fallbackResult = H.SafeCall(
                "facility_cleanup_fallback", PNC.FacilityJobs.Stop, {
                    npcId = lease.npcId, leaseId = lease.leaseId,
                    domain = lease.sourceDomain,
                }, record, reason or "task_provider_cleanup")
            cleanupOK = fallbackOK and fallbackResult ~= false
        end
    end
    if not cleanupOK then
        return false, providerReason or "TASK_CLEANUP_FAILED"
    end
    return Leases.Release(lease.leaseId, reason)
end

function H.ExternalCurrent(record)
    if record and record.runtime and record.runtime.workOrderId then
        return { taskId = "work:" .. tostring(record.runtime.workOrderId),
            precedence = "NORMAL_WORK", urgency = 0.5,
            phase = record.orderSpec and record.orderSpec.phase == "COMMIT"
                and "ATOMIC_COMMIT" or "WORKING" }
    end
    local kind = tostring(record and record.orderSpec
        and record.orderSpec.kind or "")
    local followKind = tostring(PNC.Const and PNC.Const.ORDER_FOLLOW or "follow")
    local campKind = tostring(PNC.Const and PNC.Const.ORDER_CAMP or "camp")
    if kind ~= "" and kind ~= "colony_home"
        and kind ~= followKind
        and kind ~= campKind
        and kind ~= tostring(PNC.Const and PNC.Const.ORDER_GUARD or "guard")
        and kind ~= tostring(PNC.Const and PNC.Const.ORDER_ROAM or "roam")
        and kind ~= "facility_activity"
    then
        return { taskId = "order:" .. kind, precedence = "FORCED_ORDER",
            urgency = 0.5, phase = "WORKING" }
    end
    return nil
end

function Tasking.Commands.Reevaluate(npcId, cause, event)
    local record = PNC.Registry and PNC.Registry.Get and PNC.Registry.Get(npcId)
    local diagnostics = {
        lastCause = tostring(cause or "manual"), candidates = {},
        generatedAt = PNC.Core and PNC.Core.Now and PNC.Core.Now() or 0,
        recordRevision = record and tonumber(record.recordRevision) or 0,
    }
    if type(event) == "table" then
        diagnostics.eventId = event.id
        diagnostics.eventType = event.type
        diagnostics.eventSource = event.source
        diagnostics.eventRevision = event.revision
        diagnostics.eventCauses = event.causes
    end
    Tasking.Diagnostics.byNPC[tostring(npcId)] = diagnostics
    Tasking.Diagnostics.counters.reevaluations =
        Tasking.Diagnostics.counters.reevaluations + 1
    if ScalingDiagnostics then
        ScalingDiagnostics.Increment("NPCDecisions.DecisionRuns")
    end
    if not record or record.alive == false then
        local existing = Leases.ForNPC(npcId)
        if existing then H.StopLease(existing, "npc_unavailable") end
        diagnostics.lastReason = "NPC_UNAVAILABLE"
        return false, diagnostics.lastReason
    end
    if ActorControl and ActorControl.IsPuppetOwned
        and ActorControl.IsPuppetOwned(record)
        and not (ActorControl.IsLocomotiveCarrier
            and ActorControl.IsLocomotiveCarrier(record))
    then
        diagnostics.lastReason = "DEFERRED_CHOREOGRAPHY"
        return true, Leases.ForNPC(npcId)
    end
    local current, currentOK, currentReason = H.ReconcileCurrentLease(npcId)
    if not currentOK then
        diagnostics.lastReason = currentReason or "TASK_CLEANUP_FAILED"
        return false, diagnostics.lastReason
    end
    local rt = record.runtime
    if not rt then
        rt = {}
        record.runtime = rt
    end
    local causeStr = tostring(cause or "")
    local eventType = type(event) == "table" and tostring(event.type or "") or ""
    local nowMs = diagnostics.generatedAt or 0
    local isAmbientIdleWake = current == nil
        and (causeStr == "AMBIENT_OPPORTUNITY" or eventType == "AMBIENT_OPPORTUNITY")
        and (nowMs - (tonumber(rt._lastAmbientWakeAt) or -10000)) >= 2500
    local canSkipUnchanged = causeStr ~= "manual"
        and not isAmbientIdleWake
        and not IMMEDIATE_INVALIDATE_CAUSES[causeStr]
        and not IMMEDIATE_INVALIDATE_CAUSES[eventType]
    local sig = decisionStateSignature(record, current)
    if canSkipUnchanged
        and rt._lastTaskDecisionSig == sig
        and (nowMs - (tonumber(rt._lastTaskDecisionAt) or 0)) < 1500
    then
        diagnostics.lastReason = "UNCHANGED_STATE_SKIPPED"
        return current ~= nil, current
    end
    if isAmbientIdleWake then
        rt._lastAmbientWakeAt = nowMs
    end
    rt._lastTaskDecisionSig = sig
    rt._lastTaskDecisionAt = nowMs
    local candidates, providerFailures = H.Collect(record)
    Tasking.Diagnostics.counters.candidates =
        Tasking.Diagnostics.counters.candidates + #candidates
    diagnostics.providerFailures = providerFailures
    if Tasking.Diagnostics.CaptureFullCandidates == true then
        for _, intent in ipairs(candidates) do
            diagnostics.candidates[#diagnostics.candidates + 1] = H.Copy(intent)
        end
    else
        for i = 1, #candidates do
            local intent = candidates[i]
            diagnostics.candidates[i] = {
                taskId = intent.taskId,
                kind = intent.kind,
                sourceDomain = intent.sourceDomain,
                sourceRef = intent.sourceRef,
                precedence = intent.precedence,
                urgency = intent.urgency,
            }
        end
    end
    local winner = candidates[1]
    if not winner then diagnostics.lastReason = current and "CURRENT_ONLY" or "NO_CANDIDATE"; return current ~= nil end
    if current and current.taskId == winner.taskId then
        current.urgency, current.precedence = winner.urgency, winner.precedence
        if ScalingDiagnostics then
            ScalingDiagnostics.Increment(
                "NPCDecisions.SameTaskReselections"
            )
        end
        diagnostics.lastReason = "CURRENT_TASK_CONTINUES"; return true, current
    end
    local previousTaskId
    local preemptOK, previous, didPreempt, preemptReason, preemptFailure = H.Preempt(
        record, current, winner)
    previousTaskId = previous
    if not preemptOK then
        diagnostics.lastReason = preemptReason
        if current and preemptFailure == "not_allowed" then
            return true, current
        end
        return false, diagnostics.lastReason
    end
    if didPreempt then
        Tasking.Diagnostics.counters.preemptions =
            Tasking.Diagnostics.counters.preemptions + 1
    end
    local assigned, leaseOrReason = H.Assign(winner)
    if not assigned then
        diagnostics.lastReason = leaseOrReason or "ASSIGN_FAILED"
        return false, diagnostics.lastReason
    end
    local lease = leaseOrReason
    diagnostics.lastReason, diagnostics.currentLeaseId = "ASSIGNED", lease.leaseId
    if ScalingDiagnostics then
        ScalingDiagnostics.Increment("NPCDecisions.TaskAssignments")
        if previousTaskId and previousTaskId ~= winner.taskId then
            ScalingDiagnostics.Increment("NPCDecisions.TaskSwitches")
        end
    end
    return true, lease
end

-- Immediate decisions still pass through the inbox. Removing the pending
-- entry first prevents a command that needs an immediate response from being
-- evaluated a second time by the next scheduled pump.
function Tasking.Commands.ReevaluateNow(event)
    if type(event) ~= "table" then return false, "TASK_EVENT_REQUIRED" end
    local npcId = tostring(event.npcId or "")
    if npcId == "" then return false, "TASK_EVENT_NPC_REQUIRED" end
    if Tasking.Inbox and Tasking.Inbox.Remove then
        local removed, entry = Tasking.Inbox.Remove(npcId)
        if removed then event.causes = Tasking.Inbox.Causes(entry) end
    end
    local ok, result, reason = H.SafeCall("task_reevaluate_immediate",
        Tasking.Commands.Reevaluate, { npcId = npcId,
            eventId = event.id, domain = event.source }, npcId,
        event.cause or event.type, event)
    if not ok then return false, reason or "TASK_REEVALUATION_FAILED" end
    return result, reason
end

return Tasking
