-- Corpse haul transfer, completion, and deferred world effects.
--
-- This provider owns the durable world handoff and completion lifecycle.
-- Live cleanup remains delegated through the cleanup boundary.

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local Service = PNC.CorpseHaulService
local Internal = Service.Internal
local Core = PNC.Core
local Registry = PNC.Registry
local Lifecycle = PNC.BodyLifecycle
local Work = PNC.WorkService
local WorkRepository = PNC.WorkRepository
local Status = PNC.WorkDefinitions and PNC.WorkDefinitions.STATUS or {}
local WorldEffects = PNC.WorldEffectService
local Definitions = PNC.WorkDefinitions

local operationDiagnostic = Internal.operationDiagnostic
local operationFailure = Internal.operationFailure
local assignmentForWorkOrder = Internal.assignmentForWorkOrder
local waitForWorld = Internal.waitForWorld
local isDropPointAllowed = Internal.isDropPointAllowed
local actionStatus = Internal.actionStatus
local clearWorkRuntime = Internal.clearWorkRuntime

local function transferCorpse(order, assignment, task)
    local destinationSquare = Internal.squareAt(assignment.dropX,
        assignment.dropY, assignment.dropZ)
    local corpse = task and task.corpse or nil
    local ok
    local reason

    if not destinationSquare then
        return waitForWorld(order, task, "DESTINATION_CHUNK_LOADING")
    end
    if not corpse then
        corpse = Service.GetCorpseAt(assignment.sourceX,
            assignment.sourceY, assignment.sourceZ, assignment.haulToken,
            assignment.deathMarkerId)
    end
    if not corpse then
        corpse = Service.GetCorpseAt(assignment.dropX, assignment.dropY,
            assignment.dropZ, assignment.haulToken,
            assignment.deathMarkerId)
        if corpse then
            local progressed, progressReason = Work.Commands.AddProgress(
                order.id, order.workerId, order.requiredWork)
            if progressed ~= true then
                return operationFailure(order, task, nil, "TRANSFER",
                    progressReason or "PROGRESS_REJECTED")
            end
            return true
        end
        return operationFailure(order, task, nil, "TRANSFER",
            "CORPSE_NOT_FOUND")
    end
    if not Lifecycle or not Lifecycle.Corpses
        or (task and task.carrying and not Lifecycle.Corpses.Follow)
        or (not task or (not task.carrying
            and not Lifecycle.Corpses.Move))
    then
        return operationFailure(order, task, nil, "TRANSFER",
            "CORPSE_TRANSFER_UNAVAILABLE")
    end
    if task and task.carrying and Lifecycle.Corpses.Follow then
        ok, reason = Lifecycle.Corpses.Follow(corpse,
            assignment.dropX + 0.5, assignment.dropY + 0.5,
            assignment.dropZ)
    else
        ok, reason = Lifecycle.Corpses.Move(corpse, destinationSquare,
            assignment.dropX, assignment.dropY, assignment.dropZ)
    end
    if not ok then
        return operationFailure(order, task, nil, "TRANSFER",
            reason or "CORPSE_TRANSFER_FAILED")
    end
    local data = corpse.getModData and corpse:getModData() or nil
    if data and Service.EnsureCorpseHaulMarker then
        data = Service.EnsureCorpseHaulMarker(corpse, true) or data
    end
    if data then
        data.PNC_CorpseHaulTaskId = order.id
        Internal.transmit(corpse)
    end
    local progressed, progressReason = Work.Commands.AddProgress(
        order.id, order.workerId, order.requiredWork)
    if progressed ~= true then
        return operationFailure(order, task, nil, "TRANSFER",
            progressReason or "PROGRESS_REJECTED")
    end
    return true
end

local function completeWorkOrder(order)
    local assignment = assignmentForWorkOrder(order)
    local task = Service.Runtime.byTask[tostring(order and order.id or "")]
    local record = order and Registry and Registry.Get
        and Registry.Get(order.workerId) or nil
    local corpse = assignment and Service.GetCorpseAt(assignment.dropX,
        assignment.dropY, assignment.dropZ, assignment.haulToken,
        assignment.deathMarkerId) or nil
    local data = corpse and corpse.getModData and corpse:getModData() or nil
    if not corpse or not data then
        return operationFailure(order, task, record, "COMPLETION",
            "CORPSE_NOT_AT_DESTINATION")
    end
    data.PNC_CorpseHaulTaskId = nil
    Internal.transmit(corpse)
    local marker = data.PNC_DeathMarkerID
        and Registry.GetDeathMarker and Registry.GetDeathMarker(
            data.PNC_DeathMarkerID) or nil
    if marker and marker.alive == false and PNC.BodyLifecycle
        and PNC.BodyLifecycle.Corpses
        and PNC.BodyLifecycle.Corpses.Stamp
    then
        PNC.BodyLifecycle.Corpses.Stamp(marker, corpse,
            assignment.haulToken)
        if PNC.BodyLifecycle.Corpses.Transmit then
            PNC.BodyLifecycle.Corpses.Transmit(corpse)
        end
    end
    clearWorkRuntime(order, "corpse_haul_complete")
    return true
end

-- This is a migration guard for orders written by the old shared behavior.
-- Those orders could reach 100% during SOURCE_APPROACH and then become
-- BLOCKED before the corpse was touched. Release the stale assignment and let
-- reconciliation bind the source corpse again. Do not apply this blindly to a
-- drop-phase failure: a corpse may already have been physically transferred.
local function recoverCompletionFailure(order, reason)
    if tostring(order and order.operation or "") ~= "CORPSE_HAUL"
        or tostring(reason or "") ~= "CORPSE_NOT_AT_DESTINATION"
    then
        return false
    end
    local phase = tostring(order.phase or "")
    if phase ~= "SOURCE_APPROACH" and phase ~= "" then return false end
    local released
    local releaseReason
    order.completionStarted = nil
    if Work.Commands.ReleaseAssignment and order.workerId then
        released, releaseReason = Work.Commands.ReleaseAssignment(
            order.workerId, "corpse_haul_completion_retry")
    elseif Work.Commands.ReleaseWorker and order.workerId then
        released, releaseReason = Work.Commands.ReleaseWorker(order.workerId,
            "corpse_haul_completion_retry")
    elseif Work.Commands and Work.Commands.ReleaseClaim then
        released, releaseReason = Work.Commands.ReleaseClaim(order,
            "corpse_haul_completion_retry", false, true)
    end
    if released ~= true and Work.Commands.ReleaseWorker and order.workerId then
        -- A stale or partially materialized Tasking lease must not prevent the
        -- durable claim from being repaired. CanContinue will invalidate that
        -- lease on its next reconciliation pass.
        released, releaseReason = Work.Commands.ReleaseWorker(order.workerId,
            "corpse_haul_completion_retry")
    end
    if released ~= true then return false, releaseReason end
    -- clearWorkRuntime releases the old corpse reservation. Clearing the
    -- durable token too lets reconciliation score the physical source corpse
    -- by location and stamp a fresh reservation safely.
    if order.payload then order.payload.haulToken = nil end
    order.status = Status.WAITING_FOR_WORKER
    order.progress = 0
    order.blockedReason = "CORPSE_NOT_AT_DESTINATION"
    order.updatedAt = Core.Now()
    order.revision = (tonumber(order.revision) or 0) + 1
    if WorkRepository then WorkRepository.MarkDirty() end
    if Work.Commands and Work.Commands.MarkAssignmentDirty then
        Work.Commands.MarkAssignmentDirty(order,
            "CORPSE_HAUL_COMPLETION_RETRY")
    end
    return true, "CORPSE_HAUL_COMPLETION_RETRY"
end

local function cancelWorkOrder(order)
    if order and PNC.WorkToilRunner
        and type(PNC.WorkToilRunner.AbortOrder) == "function"
    then
        PNC.WorkToilRunner.AbortOrder(order, nil,
            order.cancellationReason or "corpse_haul_cancelled")
    end
    clearWorkRuntime(
        order,
        order and order.cancellationReason or "corpse_haul_cancelled"
    )
    return true
end

---Hard safety rule: never auto-dispose corpses with PNC_DeathMarkerID
---(named NPCs/colonists) or player corpses. They always use MOVE mode.
function Service.IsProtectedCorpse(corpse, effect)
    if type(effect) == "table" then
        if effect.isPlayer == true then return true end
        if effect.deathMarkerId ~= nil and tostring(effect.deathMarkerId) ~= "" then
            return true
        end
    end
    if corpse then
        if type(corpse.isPlayer) == "function" and corpse:isPlayer() == true then
            return true
        end
        local data = corpse.getModData and corpse:getModData() or nil
        if type(data) == "table" and data.PNC_DeathMarkerID ~= nil
            and tostring(data.PNC_DeathMarkerID) ~= ""
        then
            return true
        end
    end
    return false
end

local function currentWorldAgeHours()
    if WorldEffects and type(WorldEffects.NowWorldAgeHours) == "function" then
        return WorldEffects.NowWorldAgeHours()
    end
    if PNC.WorldClock and type(PNC.WorldClock.GetWorldAgeHours) == "function" then
        local h, avail = PNC.WorldClock.GetWorldAgeHours(Core.Now(), true)
        if avail then return h end
    end
    return nil
end

local function corpseDecayHours()
    local sb = _G and _G.SandboxVars or nil
    if type(sb) == "table" and sb.HoursForCorpseRemoval ~= nil then
        return tonumber(sb.HoursForCorpseRemoval) or 0
    end
    return 216.0
end

local function terminateDeferredOrder(order, reason)
    clearWorkRuntime(order, reason)
    if Work and Work.Commands and Work.Commands.Cancel then
        Work.Commands.Cancel(order.id, reason)
    else
        order.status = Status.CANCELLED or "CANCELLED"
        order.cancellationReason = reason
        order.updatedAt = Core.Now()
        order.revision = (tonumber(order.revision) or 0) + 1
        if WorkRepository and WorkRepository.MarkDirty then
            WorkRepository.MarkDirty()
        end
    end
    if PNC.WorkBlackboard and type(PNC.WorkBlackboard.RemoveKnownCorpse) == "function"
        and order and order.baseId and order.payload
    then
        local key = order.payload.haulToken and ("tok:" .. tostring(order.payload.haulToken))
            or Internal.pointKey(order.payload.sourceX, order.payload.sourceY, order.payload.sourceZ)
        PNC.WorkBlackboard.RemoveKnownCorpse(order.baseId, key)
    end
end

local function findAlternateDropPoint(order, assignment, effect)
    local region = assignment and assignment.destinationRegion or nil
    if not region and order and order.baseId and Internal.configurationFor then
        local base = PNC.BaseService and PNC.BaseService.Get
            and PNC.BaseService.Get(order.baseId)
            or (PNC.SettlementRepository and PNC.SettlementRepository.State
                and PNC.SettlementRepository.State.bases
                and PNC.SettlementRepository.State.bases[tostring(order.baseId)])
            or nil
        local cfg = base and Internal.configurationFor(base) or nil
        region = cfg and cfg.destinationRegion or nil
    end
    if not region or not Internal.forEachRegionTile then return nil end
    local best = nil
    local bestDistSq = math.huge
    local origX = tonumber(effect.destinationX) or 0
    local origY = tonumber(effect.destinationY) or 0
    Internal.forEachRegionTile(region, function(x, y, z)
        if x == origX and y == origY and z == (tonumber(effect.destinationZ) or 0) then
            return
        end
        local sq = Internal.squareAt(x, y, z)
        if not sq then return end
        if Internal.squareState and Internal.squareState(x, y, z) ~= "walkable" then
            return
        end
        if Internal.hasCorpse and Internal.hasCorpse(sq) then return end
        if Internal.dropReserved and Internal.dropReserved(x, y, z) then return end
        local dx, dy = x - origX, y - origY
        local dSq = dx * dx + dy * dy
        if dSq < bestDistSq then
            bestDistSq = dSq
            best = { x = x, y = y, z = z, square = sq }
        end
    end)
    return best
end

local function deferredEffectFor(order, assignment)
    local payload = order and order.payload or {}
    local sourceX = tonumber(payload.carryX) or assignment.sourceX
    local sourceY = tonumber(payload.carryY) or assignment.sourceY
    local sourceZ = tonumber(payload.carryZ) or assignment.sourceZ
    local createdWorldHours = WorldEffects
        and type(WorldEffects.NowWorldAgeHours) == "function"
        and WorldEffects.NowWorldAgeHours() or nil
    return {
        kind = "CORPSE_TRANSFER", state = "PENDING",
        sourceX = sourceX, sourceY = sourceY, sourceZ = sourceZ,
        destinationX = assignment.dropX, destinationY = assignment.dropY,
        destinationZ = assignment.dropZ,
        haulToken = assignment.haulToken,
        deathMarkerId = assignment.deathMarkerId,
        createdWorldHours = createdWorldHours,
        createdAt = Core.Now(), updatedAt = Core.Now(),
    }
end

local function deferredWait(order, effect, reason)
    local now = Core.Now()
    local status = Status.WORLD_EFFECT_PENDING or "WORLD_EFFECT_PENDING"
    local sameState = order.status == status
        and tostring(effect.waitReason or "") == tostring(reason or "")
    effect.state = "PENDING"
    effect.waitReason = tostring(reason or "WORLD_UNAVAILABLE")
    if not sameState then effect.updatedAt = now end
    order.status = status
    order.blockedReason = effect.waitReason
    order.phase = "WORLD_EFFECT_PENDING"
    order.livePhase = nil
    if not sameState then
        order.lastProgressAt, order.updatedAt = now, now
        order.revision = (tonumber(order.revision) or 0) + 1
    end
    if WorldEffects and WorldEffects.MarkPending then
        WorldEffects.MarkPending("WORK_ORDER", order, effect,
            effect.waitReason)
    elseif Internal.indexPendingWorldEffect then
        Internal.indexPendingWorldEffect(order)
    end
    if not sameState and WorkRepository then WorkRepository.MarkDirty() end
    return { status = "RETRY_WAIT", reason = effect.waitReason }
end

local function anyCorpseInSquare(square)
    local found = false
    if not square or not Lifecycle or not Lifecycle.Corpses
        or not Lifecycle.Corpses.ForEach
    then return false end
    Lifecycle.Corpses.ForEach(square, function()
        found = true
    end)
    return found
end

local function finishDeferredTransfer(order, effect, corpse)
    if effect.state ~= "APPLIED" then
        effect.state = "APPLIED"
        effect.appliedAt = Core.Now()
        effect.updatedAt = effect.appliedAt
        if corpse and corpse.getModData then
            local data = corpse:getModData()
            if Service.EnsureCorpseHaulMarker then
                data = Service.EnsureCorpseHaulMarker(corpse, true) or data
            end
            if data then
                data.PNC_CorpseHaulTaskId = order.id
                Internal.transmit(corpse)
            end
        end
    end
    local completed, completionResult = Work.Commands.CompleteDeferred(
        order.id, "corpse_transfer_applied")
    if completed ~= true then
        -- Keep the identity token until the durable order reaches COMPLETED;
        -- a retry can still find the already-moved corpse after a save or
        -- transient command failure.
        effect.state = "PENDING"
        effect.waitReason = "WORLD_COMPLETION_RETRY"
        effect.updatedAt = Core.Now()
        if Internal.indexPendingWorldEffect then
            Internal.indexPendingWorldEffect(order)
        end
        if WorkRepository then WorkRepository.MarkDirty() end
        return {
            status = "RETRY_WAIT",
            reason = tostring(completionResult or "WORLD_COMPLETION_RETRY"),
        }
    end
    -- Runtime cleanup is safe only after the same corpse object has been
    -- verified at the destination and the durable order is terminal. It also
    -- removes the temporary token.
    clearWorkRuntime(order, "corpse_transfer_applied")
    if Internal.indexPendingWorldEffect then
        Internal.indexPendingWorldEffect(order)
    end
    if WorkRepository then WorkRepository.MarkDirty() end
    return {
        status = "APPLIED",
        reason = tostring(completionResult or "CORPSE_TRANSFER_APPLIED"),
    }
end

local function applyDeferredTransfer(order)
    local assignment = assignmentForWorkOrder(order)
    local effect = order and order.worldEffect
    local sourceSquare
    local destinationSquare
    local corpse
    if not order or not assignment or type(effect) ~= "table" then
        return {
            status = "TERMINAL_DROP",
            reason = "WORLD_EFFECT_PAYLOAD_INVALID",
        }
    end
    if effect.state == "APPLIED" then
        return finishDeferredTransfer(order, effect)
    end

    -- HoursForCorpseRemoval decay expiry -> TERMINAL_DROP (CORPSE_DECAYED)
    local decayHours = corpseDecayHours()
    local nowHours = currentWorldAgeHours()
    local createdHours = tonumber(effect.createdWorldHours)
    if decayHours > 0 and nowHours ~= nil and createdHours ~= nil
        and (nowHours - createdHours) >= decayHours
    then
        terminateDeferredOrder(order, "CORPSE_DECAYED")
        return {
            status = "TERMINAL_DROP",
            state = "TERMINAL_DROP",
            reason = "CORPSE_DECAYED",
        }
    end

    sourceSquare = Internal.squareAt(effect.sourceX, effect.sourceY,
        effect.sourceZ)
    if not sourceSquare then
        return deferredWait(order, effect, "SOURCE_CHUNK_LOADING")
    end

    -- Check opt-in DISPOSE performance mode (strictly never for protected corpses).
    local haulMode = Service.GetHaulMode and Service.GetHaulMode(order.baseId)
        or "MOVE"
    corpse = Service.GetCorpseAt(effect.sourceX, effect.sourceY,
        effect.sourceZ, effect.haulToken, effect.deathMarkerId)
    if haulMode == "DISPOSE" then
        if not corpse then
            local alreadyAtDest = Service.GetCorpseAt(effect.destinationX,
                effect.destinationY, effect.destinationZ,
                effect.haulToken, effect.deathMarkerId)
            if alreadyAtDest then
                return finishDeferredTransfer(order, effect, alreadyAtDest)
            end
            terminateDeferredOrder(order, "SOURCE_CORPSE_MISSING")
            return {
                status = "TERMINAL_DROP",
                state = "CONFLICT",
                reason = "SOURCE_CORPSE_MISSING",
            }
        end
        if not Service.IsProtectedCorpse(corpse, effect) then
            if type(sourceSquare.removeCorpse) == "function" then
                -- Build 42 verified: removeCorpse(body, false) broadcasts
                -- RemoveCorpseFromMap on dedicated servers (IsoGridSquare.java:3035).
                sourceSquare:removeCorpse(corpse, false)
                local done = finishDeferredTransfer(order, effect, nil)
                if type(done) == "table" and done.status == "APPLIED" then
                    done.reason = "CORPSE_DISPOSED"
                end
                return done
            end
            return deferredWait(order, effect, "CORPSE_DISPOSE_UNAVAILABLE")
        end
        -- Protected corpse (PNC_DeathMarkerID or player): force MOVE mode below!
    end

    destinationSquare = Internal.squareAt(effect.destinationX,
        effect.destinationY, effect.destinationZ)
    if not destinationSquare then
        return deferredWait(order, effect, "DESTINATION_CHUNK_LOADING")
    end
    local destCorpse = Service.GetCorpseAt(effect.destinationX, effect.destinationY,
        effect.destinationZ, effect.haulToken, effect.deathMarkerId)
    if destCorpse then
        return finishDeferredTransfer(order, effect, destCorpse)
    end
    local destBlocked = (Internal.squareState
        and Internal.squareState(effect.destinationX, effect.destinationY,
            effect.destinationZ) ~= "walkable")
        or anyCorpseInSquare(destinationSquare)
    if destBlocked then
        local alternate = findAlternateDropPoint(order, assignment, effect)
        if alternate then
            effect.destinationX = alternate.x
            effect.destinationY = alternate.y
            effect.destinationZ = alternate.z
            if order.payload then
                order.payload.dropX = alternate.x
                order.payload.dropY = alternate.y
                order.payload.dropZ = alternate.z
            end
            destinationSquare = alternate.square
            if WorkRepository and WorkRepository.MarkDirty then
                WorkRepository.MarkDirty()
            end
        else
            return deferredWait(order, effect, "DESTINATION_OCCUPIED")
        end
    end
    if not corpse then
        return deferredWait(order, effect, "SOURCE_CORPSE_MISSING")
    end
    if not Lifecycle or not Lifecycle.Corpses
        or not Lifecycle.Corpses.Move
    then
        return deferredWait(order, effect, "CORPSE_TRANSFER_UNAVAILABLE")
    end
    local moved, moveReason = Lifecycle.Corpses.Move(corpse,
        destinationSquare, effect.destinationX, effect.destinationY,
        effect.destinationZ)
    if not moved then
        return deferredWait(order, effect,
            moveReason or "CORPSE_TRANSFER_RETRY")
    end
    return finishDeferredTransfer(order, effect, corpse)
end

Internal.transferCorpse = transferCorpse
Internal.completeWorkOrder = completeWorkOrder
Internal.recoverCompletionFailure = recoverCompletionFailure
Internal.cancelWorkOrder = cancelWorkOrder
Internal.deferredEffectFor = deferredEffectFor
Internal.deferredWait = deferredWait
Internal.anyCorpseInSquare = anyCorpseInSquare
Internal.finishDeferredTransfer = finishDeferredTransfer
Internal.applyDeferredTransfer = applyDeferredTransfer

return Service
