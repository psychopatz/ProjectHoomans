-- Managed-body safety enforcement and suppressed-state recovery.

local LiveBodyControl = PNC.LiveBodyControl
local Internal = LiveBodyControl.Internal
local Core = PNC.Core
local Diagnostics = PNC.PerformanceScalingDiagnostics
local ActorControl = PNC.ActorControl
local SAFETY_REPAIR_LOGGED = setmetatable({}, { __mode = "k" })

function LiveBodyControl.EnforceManagedSafety(zombie, source, verifiedManaged)
    local actionState
    local hadTarget
    local wasUseless
    local hadTeeth
    local hadNativeCorpseDragFlag
    local modData
    local npcId
    local record
    local keepEngineMovementActive
    local now
    local actionLeaseActive
    local managedTraversalOwner
    local pathLane
    local unsafeNativeTraversalState
    local needsImmediateRepair
    local presentationKind
    local presentationReason
    local presentationLockActive
    local bumpType
    local puppetOwned
    local puppetSafetyBoundary
    if not zombie then
        return false
    end
    if verifiedManaged ~= true then
        if not Core or not Core.IsManagedNPCBody
            or not Core.IsManagedNPCBody(zombie)
        then
            return false
        end
    end
    if LiveBodyControl.RefreshNativeRemoteHeartbeat then
        LiveBodyControl.RefreshNativeRemoteHeartbeat(zombie)
    end
    if PNC.Registry and PNC.Registry.FindRecordByZombie then
        record = PNC.Registry.FindRecordByZombie(zombie)
    end
    if record
        and record.runtime
        and record.runtime.facilityActivity
        and record.runtime.facilityActivity.sleepWakePending == true
        and PNC.FacilityJobsBehaviorInternal
        and PNC.FacilityJobsBehaviorInternal.TickSleepWake
    then
        -- A stopped sleep scene may be followed by an order change, which
        -- removes FacilityActivity from normal job selection. Pump its wake
        -- transaction from the shared safety heartbeat so native release and
        -- surface cleanup cannot be stranded.
        PNC.FacilityJobsBehaviorInternal.TickSleepWake(record, zombie)
        return true
    end
    modData = zombie.getModData and zombie:getModData() or nil
    now = Core.Now and Core.Now() or 0
    if modData and modData.PNC_BumpReleasePending == true
        and PNC.Animation and PNC.Animation.PumpBumpRelease
    then
        PNC.Animation.PumpBumpRelease(zombie, now)
    end
    puppetOwned = ActorControl and ActorControl.IsPuppetOwned
        and ActorControl.IsPuppetOwned(record) or false
    if puppetOwned then
        puppetSafetyBoundary = zombie.getVehicle
            and zombie:getVehicle() ~= nil
            or zombie.isSeatedInVehicle
            and zombie:isSeatedInVehicle()
            or LiveBodyControl.IsPresentationCombatActive
            and LiveBodyControl.IsPresentationCombatActive(record, now)
            or PNC.PathService and PNC.PathService.IsTraversalActive
            and PNC.PathService.IsTraversalActive(record, zombie)
            or LiveBodyControl.IsGrounded
            and LiveBodyControl.IsGrounded(zombie)
            or false
    end
    presentationKind, presentationReason =
        LiveBodyControl.ResolveStationaryPresentation(record, now)
    presentationLockActive = presentationKind ~= nil
    bumpType = tostring(modData and modData.PNC_BumpRequestedType or "")
    -- A pre-fix seat lease may still carry the old default (false). Repair
    -- that state at the guard boundary so the lease cannot make this managed
    -- body useful while the seat owns the presentation.
    if presentationLockActive
        and modData
        and Internal.hasBumpActionLease(zombie, now)
        and LiveBodyControl.IsStationaryPresentationBumpType(
            presentationKind,
            bumpType
        )
    then
        modData.PNC_BumpKeepUseless = true
    end
    keepEngineMovementActive =
        LiveBodyControl.ShouldKeepEngineMovementActive(record, zombie)
    hadTarget = zombie.getTarget and zombie:getTarget() ~= nil or false
    wasUseless = zombie.isUseless and zombie:isUseless() or false
    hadTeeth = zombie.isNoTeeth and not zombie:isNoTeeth() or false
    hadNativeCorpseDragFlag = zombie.isReanimatedForGrappleOnly
        and zombie:isReanimatedForGrappleOnly() or false
    actionState = LiveBodyControl.GetActionStateName(zombie)
    unsafeNativeTraversalState = actionState == "climbfence"
        or actionState == "climbwindow"
    pathLane = record and record.runtime
        and record.runtime.pathing or nil
    managedTraversalOwner = modData
        and modData.PNC_BumpActionLease == true
        and LiveBodyControl.IsTraversalBumpType
        and LiveBodyControl.IsTraversalBumpType(
            modData.PNC_BumpRequestedType
        )
        or pathLane
        and (pathLane.traversalAction ~= nil
            or pathLane.vanillaFenceAction ~= nil)
        or false
    local hitReactionLeaseActive = modData
        and modData.PNC_PlayerHitReactionUntil ~= nil
        and now <= (tonumber(modData.PNC_PlayerHitReactionUntil) or 0)
        and not Internal.intentionallyGrounded(record)
        and Internal.isDamageReactionState(actionState)
        or false
    actionLeaseActive = Internal.hasBumpActionLease(zombie, now)
        or Internal.hasNativeGetUpLease(zombie, now)
        or hitReactionLeaseActive
        or managedTraversalOwner
        or keepEngineMovementActive
            and (Internal.GROUNDED_STATES[actionState] == true
                or Internal.GETUP_STATES[actionState] == true)
    if actionState == "thump" and Diagnostics then
        Diagnostics.Increment("Body.UnsafeThumpStates")
    end
    needsImmediateRepair = hadTarget
        or (not wasUseless and not keepEngineMovementActive)
        or hadTeeth
        or hadNativeCorpseDragFlag
        or presentationLockActive
            and LiveBodyControl.IsPresentationNativeResetState(actionState)
        or (
            (not keepEngineMovementActive or unsafeNativeTraversalState)
            and not actionLeaseActive
            and (not puppetOwned or puppetSafetyBoundary == true)
            and LiveBodyControl.IsSuppressedActionState(actionState)
        )
    LiveBodyControl.MaintainHumanizedBody(
        zombie,
        now,
        keepEngineMovementActive,
        needsImmediateRepair
    )
    -- MaintainHumanizedBody is intentionally cadence-bounded. The native
    -- target boundary is not: Java updates can enter lunge/fence code in the
    -- same frame as this callback, so clear player-shaped combat intent on
    -- every managed-body heartbeat.
    if LiveBodyControl.EnforceManagedNativeIntent then
        LiveBodyControl.EnforceManagedNativeIntent(zombie)
    end
    if (not keepEngineMovementActive or unsafeNativeTraversalState)
        and not actionLeaseActive
        and (not puppetOwned or puppetSafetyBoundary == true)
        and LiveBodyControl.IsSuppressedActionState(actionState)
    then
        LiveBodyControl.SuppressZombieState(zombie, nil, now, true)
    end
    if presentationLockActive
        and (not puppetOwned or puppetSafetyBoundary == true)
    then
        -- The shared suppressed-state list intentionally does not claim
        -- turnalerted. Stationary presentation ownership does: it is a
        -- native zombie alert transition that can otherwise reacquire
        -- movement after this callback.
        LiveBodyControl.ReleasePresentationMovement(
            record,
            zombie,
            presentationReason
        )
        Internal.clearVanillaIntent(zombie)
        if LiveBodyControl.IsPresentationNativeResetState(actionState)
        then
            LiveBodyControl.ResetPresentationNativeMovementState(zombie)
        end
    end
    if (not wasUseless and not keepEngineMovementActive)
        and not hadTarget
        and not hadTeeth
        and not hadNativeCorpseDragFlag
    then
        if Diagnostics then
            Diagnostics.Increment("Body.UselessRestored")
        end
    end
    if (
            hadTarget
            or hadTeeth
            or hadNativeCorpseDragFlag
        )
        and not SAFETY_REPAIR_LOGGED[zombie]
        and Core.LogWarn
    then
        SAFETY_REPAIR_LOGGED[zombie] = true
        npcId = modData and modData.PNC_UUID or "unknown"
        Core.LogWarn("human_safety_repaired npc=" .. tostring(npcId)
            .. " source=" .. tostring(source or "unknown")
            .. " target=" .. tostring(hadTarget)
            .. " useless=" .. tostring(wasUseless)
            .. " hadTeeth=" .. tostring(hadTeeth)
            .. " nativeCorpseDragFlag=" .. tostring(hadNativeCorpseDragFlag))
    end
    return true
end

function LiveBodyControl.SuppressZombieState(
    zombie,
    lane,
    now,
    bodyFlagsApplied
)
    local actionState = LiveBodyControl.GetActionStateName(zombie)
    local needsIdleReset
    if not zombie then return false, actionState end
    if not LiveBodyControl.IsSuppressedActionState(actionState) then
        return false, actionState
    end
    if bodyFlagsApplied ~= true then
        LiveBodyControl.ApplyHumanizedBodyFlags(zombie)
    end
    LiveBodyControl.TrySilenceEmitter(zombie, lane, now)
    needsIdleReset = Internal.IDLE_RESET_STATES[actionState or ""] == true
    if Internal.isDamageReactionState(actionState) then
        LiveBodyControl.ReleaseDamageReaction(zombie, actionState)
    end
    if zombie.setVariable and actionState == "climbfence" then
        zombie:setVariable("ClimbFenceStarted", false)
        zombie:setVariable("ClimbFenceFinished", true)
        zombie:setVariable("ClimbFenceOutcome", "")
    elseif zombie.setVariable and actionState == "climbwindow" then
        zombie:setVariable("ClimbWindowStarted", false)
        zombie:setVariable("ClimbWindowFinished", true)
        zombie:setVariable("ClimbWindowOutcome", "")
    elseif actionState == "turnalerted" then
        if zombie.setVariable then
            zombie:setVariable("TurnAlertedValue", "")
        end
        if zombie.reportEvent then
            zombie:reportEvent("ActiveAnimFinishing")
        end
    elseif actionState == "bumped" then
        -- ActionContext exits bumped via zombie/bumped/to_idle.xml
        -- (<isTrue>BumpAnimFinished</isTrue>) and immediately re-enters bumped
        -- from idle/walktoward whenever getBumpType() is non-empty. Clear the
        -- selector and assert both completion latches so the graph exits.
        if zombie.setBumpType then zombie:setBumpType("") end
        if zombie.setBumpDone then zombie:setBumpDone(true) end
        if zombie.setVariable then
            zombie:setVariable("BumpDone", true)
            zombie:setVariable("BumpAnimFinished", true)
        end
        if zombie.reportEvent then
            zombie:reportEvent("ActiveAnimFinishing")
        end
    end
    if actionState == "bumped" then
        -- Keep the body useful for this settle tick so ActionContext evaluates
        -- to_idle.xml before humanized useless mode is reapplied.
        LiveBodyControl.SetManagedBodyUseless(zombie, false, true)
    else
        LiveBodyControl.SetManagedBodyUseless(zombie, true)
    end
    if needsIdleReset
        and zombie.changeState
        and ZombieIdleState
        and ZombieIdleState.instance
    then
        zombie:changeState(ZombieIdleState.instance())
        LiveBodyControl.TrySilenceEmitter(zombie, lane, now)
    end
    return true, actionState
end
