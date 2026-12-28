if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

local Provider = PNC.AutonomyTaskProvider
local I = Provider.Internal
local Scorer, CoPresence = I.Scorer, I.CoPresence
local executors, nowMs, liveZombie, resolveRecord, buildContextMap =
    I.executors, I.nowMs, I.liveZombie, I.resolveRecord, I.buildContextMap
local FollowSeatPolicy = PNC.Autonomy and PNC.Autonomy.FollowSeatPolicy
    or require "PNC/Tasking/Autonomy/PNC_FollowSeatPolicy"

function Provider.Assign(intent)
    local record = resolveRecord(intent.npcId)
    if not record or record.alive == false then
        return nil, "NPC_UNAVAILABLE"
    end
    local at = nowMs()
    local adId = tostring(intent.adId or intent.sourceRef or "")
    local ctx = intent.autonomyContext
    if not ctx then
        local cache = record.runtime and record.runtime._autonomyEvalCache or nil
        if cache and cache.at == at and type(cache.contexts) == "table" then
            ctx = cache.contexts[adId]
        end
    end
    if not ctx then
        local contexts = buildContextMap(record, at)
        ctx = contexts[adId]
    end
    if not ctx then
        Scorer.RecordFailure(intent.npcId, adId, "CONTEXT_EXPIRED", at)
        return nil, "AUTONOMY_CONTEXT_UNAVAILABLE"
    end

    local claims = PNC.Tasking and PNC.Tasking.Claims or nil
    local live = liveZombie(intent.npcId)
    local acquired = nil
    local exec = executors()
    local ambient = exec.FacilitySeat
    local claimKey = tostring(ctx.claimKey or intent.claimKey or ("autonomy:" .. adId .. ":" .. tostring(intent.npcId)))

    if ctx.kind == "facility_seat" then
        if not ambient or type(ambient.AcquireSeat) ~= "function" then
            Scorer.RecordFailure(intent.npcId, adId, "SEAT_SERVICE_UNAVAILABLE", at)
            return nil, "SEAT_SERVICE_UNAVAILABLE"
        end
        acquired = ambient.AcquireSeat(record, live, ctx.camp, ctx.base)
        if not acquired or not acquired.target then
            Scorer.RecordFailure(intent.npcId, adId, "SEAT_UNAVAILABLE", at)
            return nil, "SEAT_UNAVAILABLE"
        end
        claimKey = "facility_seat:"
            .. tostring(acquired.facilityId or (ctx.base and ctx.base.id) or "ambient")
            .. ":" .. tostring(acquired.resourceKey or acquired.id or record.id)
    end

    local claimKeys = nil
    if claims and type(claims.Acquire) == "function" then
        local claimed, claimOrReason = claims.Acquire(claimKey, intent.npcId, {
            domain = Provider.DOMAIN,
            ttlMs = Provider.DEFAULT_CLAIM_TTL_MS,
            at = at,
            metadata = { adId = adId, kind = ctx.kind },
        })
        if not claimed then
            if acquired and acquired.reservationId and PNC.FacilityReservations
                and type(PNC.FacilityReservations.Release) == "function"
            then
                PNC.FacilityReservations.Release(acquired.reservationId, "autonomy_claim_conflict")
            end
            Scorer.RecordFailure(intent.npcId, adId, claimOrReason, at)
            return nil, tostring(claimOrReason or "AUTONOMY_CLAIM_CONFLICT")
        end
        claimKeys = { claimKey }
    end

    local ok = false
    local startReason = nil
    if ctx.kind == "facility_seat" then
        if ambient and type(ambient.StartSeat) == "function" then
            ok, startReason = ambient.StartSeat(record, acquired, ctx.camp, live)
            if ok and FollowSeatPolicy and FollowSeatPolicy.IsFollowing(record) then
                local seatInfo = FollowSeatPolicy.DescribeSeatObject(acquired)
                FollowSeatPolicy.EmitSeatBeat(record, seatInfo, at)
            end
        end
    elseif ctx.kind == "roaming_seat" then
        local roamingSeat = exec.RoamingSeat
        if roamingSeat and type(roamingSeat.StartCandidate) == "function" then
            ok, startReason = roamingSeat.StartCandidate(record, live, ctx.candidate, at, ctx.ownerKind or "roam")
            if ok and ctx.ownerKind == "follow" and FollowSeatPolicy then
                local seatInfo = FollowSeatPolicy.DescribeSeatObject(ctx.candidate)
                FollowSeatPolicy.EmitSeatBeat(record, seatInfo, at)
            end
        end
    elseif ctx.kind == "roam_ambient" then
        local roamAmbient = exec.RoamAmbient
        if roamAmbient then
            local plan = ctx.plan
            if plan and plan.action == "sleep" and roamAmbient.StartSleep and ctx.sleepCandidate then
                ok, startReason = roamAmbient.StartSleep(record, live, plan, ctx.sleepCandidate, at)
            elseif plan and roamAmbient.StartInstantAction then
                ok, startReason = roamAmbient.StartInstantAction(record, live, plan, at)
            end
        end
    end

    if not ok then
        if claimKeys and claims and type(claims.Release) == "function" then
            claims.Release(claimKey, intent.npcId, "autonomy_start_failed")
        end
        if acquired and acquired.reservationId and PNC.FacilityReservations
            and type(PNC.FacilityReservations.Release) == "function"
        then
            PNC.FacilityReservations.Release(acquired.reservationId, "autonomy_start_failed")
        end
        Scorer.RecordFailure(intent.npcId, adId, startReason or "AUTONOMY_START_FAILED", at)
        return nil, tostring(startReason or "AUTONOMY_START_FAILED")
    end

    local reservationId = acquired and acquired.reservationId or nil
    if not reservationId and ctx.kind == "roaming_seat" and record.runtime and record.runtime.roamingSeat then
        reservationId = record.runtime.roamingSeat.reservationId
    elseif not reservationId and ctx.kind == "roam_ambient" and record.runtime and record.runtime.roamAmbient then
        reservationId = record.runtime.roamAmbient.reservationId
    elseif not reservationId and ctx.kind == "facility_seat" and record.runtime and record.runtime.facilityActivity then
        reservationId = record.runtime.facilityActivity.reservationId
    end

    return {
        adId = adId,
        kind = ctx.kind,
        claimKey = claimKey,
        claimKeys = claimKeys,
        claimOwnerId = tostring(intent.npcId),
        reservationId = reservationId,
        situationId = ctx.situationId,
        capability = intent.capability,
        executionMode = live and "LIVE" or "ABSTRACT",
    }
end

function Provider.Start(lease, assignment)
    if type(lease) ~= "table" then return false, "LEASE_REQUIRED" end
    local record = resolveRecord(lease.npcId)
    if not record then return false, "NPC_UNAVAILABLE" end
    local at = nowMs()
    record.runtime = type(record.runtime) == "table" and record.runtime or {}
    local adId = assignment and assignment.adId or lease.sourceRef
    local kind = assignment and assignment.kind or nil
    record.runtime.autonomyAdId = adId
    record.runtime.autonomyKind = kind
    record.runtime.taskLeaseId = lease.leaseId
    if kind == "facility_seat" and type(record.runtime.facilityActivity) == "table" then
        record.runtime.facilityActivity.taskLeaseId = lease.leaseId
    elseif kind == "roaming_seat" and type(record.runtime.roamingSeat) == "table" then
        record.runtime.roamingSeat.taskLeaseId = lease.leaseId
    elseif kind == "roam_ambient" and type(record.runtime.roamAmbient) == "table" then
        record.runtime.roamAmbient.taskLeaseId = lease.leaseId
    end
    Provider.RegistryByLease[lease.leaseId] = {
        adId = adId,
        kind = kind,
        claimKey = assignment and assignment.claimKey or nil,
        nextClaimRenewAt = at + Provider.CLAIM_RENEW_INTERVAL_MS,
    }
    CoPresence.TryTriggerForNPC(record, at, {
        adId = adId,
        situationId = assignment and assignment.situationId or nil,
    })
    return true
end

function Provider.CanContinue(lease)
    if type(lease) ~= "table" then return false, "LEASE_REQUIRED" end
    local record = resolveRecord(lease.npcId)
    if not record or record.alive == false then return false, "NPC_UNAVAILABLE" end
    if FollowSeatPolicy then
        local shouldSnap, snapReason = FollowSeatPolicy.ShouldSnapOutOfRelax(record)
        if shouldSnap then
            return false, snapReason or "follow_owner_moved_away"
        end
    end
    local meta = Provider.RegistryByLease[lease.leaseId]
    local runtime = type(record.runtime) == "table" and record.runtime or {}
    local kind = meta and meta.kind or runtime.autonomyKind
    if kind == "facility_seat" then
        return runtime.facilityActivity ~= nil, runtime.facilityActivity == nil and "FACILITY_ACTIVITY_ENDED" or nil
    elseif kind == "roaming_seat" then
        return runtime.roamingSeat ~= nil, runtime.roamingSeat == nil and "ROAMING_SEAT_ENDED" or nil
    elseif kind == "roam_ambient" then
        return runtime.roamAmbient ~= nil, runtime.roamAmbient == nil and "ROAM_AMBIENT_ENDED" or nil
    end
    return false, "AUTONOMY_STATE_MISSING"
end

function Provider.Tick(lease)
    if type(lease) ~= "table" then return false, "LEASE_REQUIRED" end
    local record = resolveRecord(lease.npcId)
    if not record or record.alive == false then
        return PNC.Tasking.Commands.Complete(lease.leaseId, "NPC_UNAVAILABLE")
    end
    local at = nowMs()
    local meta = Provider.RegistryByLease[lease.leaseId]
    local claims = PNC.Tasking and PNC.Tasking.Claims or nil
    if meta and meta.claimKey and claims and type(claims.Renew) == "function"
        and at >= (tonumber(meta.nextClaimRenewAt) or 0)
    then
        claims.Renew(meta.claimKey, lease.npcId, Provider.DEFAULT_CLAIM_TTL_MS, at)
        meta.nextClaimRenewAt = at + Provider.CLAIM_RENEW_INTERVAL_MS
    end
    local runtime = type(record.runtime) == "table" and record.runtime or {}
    local kind = meta and meta.kind or runtime.autonomyKind
    local live = liveZombie(lease.npcId)

    if FollowSeatPolicy then
        local shouldSnap, snapReason = FollowSeatPolicy.ShouldSnapOutOfRelax(record)
        if shouldSnap then
            FollowSeatPolicy.MarkScanAttempt(record, at)
            if snapReason == "follow_owner_moved_away" then
                FollowSeatPolicy.EmitRejoinBeat(record, at)
            end
            return PNC.Tasking.Commands.Cancel(lease.leaseId, snapReason or "follow_owner_moved_away")
        end
    end

    if kind == "facility_seat" then
        if not runtime.facilityActivity then
            return PNC.Tasking.Commands.Complete(lease.leaseId, "AUTONOMY_FACILITY_COMPLETE")
        end
        if PNC.FacilityJobs then
            if type(PNC.FacilityJobs.TickRecord) == "function" then
                PNC.FacilityJobs.TickRecord(record, live, at)
            elseif type(PNC.FacilityJobs.Tick) == "function" then
                PNC.FacilityJobs.Tick(record, live, at)
            end
        end
        if not runtime.facilityActivity then
            return PNC.Tasking.Commands.Complete(lease.leaseId, "AUTONOMY_FACILITY_COMPLETE")
        end
        lease.lastProgressAt = at
        return true
    elseif kind == "roaming_seat" then
        if not runtime.roamingSeat then
            return PNC.Tasking.Commands.Complete(lease.leaseId, "AUTONOMY_SEAT_COMPLETE")
        end
        local roamingSeat = executors().RoamingSeat
        if roamingSeat and type(roamingSeat.Tick) == "function" then
            roamingSeat.Tick(record, live, at)
        end
        if not runtime.roamingSeat then
            return PNC.Tasking.Commands.Complete(lease.leaseId, "AUTONOMY_SEAT_COMPLETE")
        end
        lease.lastProgressAt = at
        return true
    elseif kind == "roam_ambient" then
        if not runtime.roamAmbient then
            return PNC.Tasking.Commands.Complete(lease.leaseId, "AUTONOMY_AMBIENT_COMPLETE")
        end
        local holdUntil = tonumber(runtime.socialHoldUntil) or 0
        if holdUntil > 0 then
            if at < holdUntil and runtime.combatTarget == nil and runtime.attackAction == nil then
                lease.lastProgressAt = at
                return true
            end
            runtime.socialHoldUntil = nil
        end
        local roamAmbient = executors().RoamAmbient
        if roamAmbient and type(roamAmbient.Tick) == "function" then
            roamAmbient.Tick(record, live, at)
        end
        if not runtime.roamAmbient then
            return PNC.Tasking.Commands.Complete(lease.leaseId, "AUTONOMY_AMBIENT_COMPLETE")
        end
        lease.lastProgressAt = at
        return true
    end

    return PNC.Tasking.Commands.Complete(lease.leaseId, "AUTONOMY_STATE_MISSING")
end

local function cleanupLeaseState(lease, reason, isAbort)
    if type(lease) ~= "table" then return true end
    local record = resolveRecord(lease.npcId)
    local meta = Provider.RegistryByLease[lease.leaseId]
    Provider.RegistryByLease[lease.leaseId] = nil
    local claims = PNC.Tasking and PNC.Tasking.Claims or nil
    if claims and type(claims.ReleaseByLease) == "function" then
        claims.ReleaseByLease(lease.leaseId, reason or "autonomy_lease_released")
    end
    if record and record.runtime then
        local runtime = record.runtime
        local live = liveZombie(lease.npcId)
        local kind = meta and meta.kind or runtime.autonomyKind
        local adId = meta and meta.adId or runtime.autonomyAdId or lease.sourceRef
        local exec = executors()
        if kind == "facility_seat" and runtime.facilityActivity then
            local ambient = exec.FacilitySeat
            if ambient and type(ambient.StopSeat) == "function" then
                ambient.StopSeat(record, reason or "autonomy_cancelled")
            elseif PNC.FacilityJobs and type(PNC.FacilityJobs.Stop) == "function" then
                PNC.FacilityJobs.Stop(record, reason or "autonomy_cancelled")
            end
        elseif kind == "roaming_seat" and runtime.roamingSeat then
            if exec.RoamingSeat and type(exec.RoamingSeat.Stop) == "function" then
                exec.RoamingSeat.Stop(record, live, reason or "autonomy_cancelled")
            end
        elseif kind == "roam_ambient" and runtime.roamAmbient then
            if exec.RoamAmbient and type(exec.RoamAmbient.Stop) == "function" then
                exec.RoamAmbient.Stop(record, live, reason or "autonomy_cancelled", "task_preempted")
            end
        end
        if runtime.taskLeaseId == lease.leaseId then
            runtime.taskLeaseId = nil
        end
        runtime.autonomyAdId = nil
        runtime.autonomyKind = nil
        if isAbort and adId then
            Scorer.RecordFailure(lease.npcId, adId, reason or "autonomy_aborted", nowMs())
        end
    end
    return true
end

function Provider.Cancel(lease, reason)
    return cleanupLeaseState(lease, reason, true)
end

function Provider.Complete(lease, reason)
    return cleanupLeaseState(lease, reason, false)
end

function Provider.RollbackAssignment(intent, assignment, reason)
    local record = intent and resolveRecord(intent.npcId) or nil
    local live = intent and liveZombie(intent.npcId) or nil
    local kind = assignment and assignment.kind or nil
    if record and record.runtime then
        local exec = executors()
        if kind == "facility_seat" and record.runtime.facilityActivity then
            local ambient = exec.FacilitySeat
            if ambient and type(ambient.StopSeat) == "function" then
                ambient.StopSeat(record, reason or "autonomy_rollback")
            end
        elseif kind == "roaming_seat" and record.runtime.roamingSeat
            and exec.RoamingSeat and exec.RoamingSeat.Stop
        then
            exec.RoamingSeat.Stop(record, live, reason or "autonomy_rollback")
        elseif kind == "roam_ambient" and record.runtime.roamAmbient
            and exec.RoamAmbient and exec.RoamAmbient.Stop
        then
            exec.RoamAmbient.Stop(record, live, reason or "autonomy_rollback", "rollback")
        end
    end
    if intent and intent.npcId and (intent.adId or intent.sourceRef) then
        Scorer.RecordFailure(intent.npcId, intent.adId or intent.sourceRef, reason or "autonomy_rollback", nowMs())
    end
    return true
end
