PNC = PNC or {}
PNC.Animation = PNC.Animation or {}
PNC.Animation.Internal = PNC.Animation.Internal or {}

local Animation = PNC.Animation
local Internal = Animation.Internal
local Core = PNC.Core
local LiveBodyControl = PNC.LiveBodyControl
local LocomotionProfiles = PNC.LocomotionProfiles
local AnimationTrace = PNC.AnimationTrace
local Diagnostics = PNC.PerformanceScalingDiagnostics

-- Long actions such as self-treatment own the selector for their whole
-- authority window. Extend a healthy selector without replaying it; if the
-- engine dropped the bumped state early, restart the same PNC-owned node.
function Animation.MaintainBump(
    zombie,
    record,
    bumpType,
    leaseUntil,
    options
)
    local modData
    local resolvedBumpType
    local now
    if not zombie then
        return false, "no_body"
    end
    now = Core and Core.Now and Core.Now() or 0
    local leaseNum = tonumber(leaseUntil) or 0
    if leaseNum > 0 and now >= leaseNum then
        return false, "lease_expired"
    end
    resolvedBumpType = Animation.ResolveBumpType(bumpType)
    modData = zombie.getModData and zombie:getModData() or nil
    if modData
        and tostring(modData.PNC_BumpRequestedType or "")
            == tostring(resolvedBumpType)
        and Animation.IsBumpActionActive(zombie, now)
    then
        modData.PNC_BumpActionLeaseUntil = math.max(
            tonumber(modData.PNC_BumpActionLeaseUntil) or 0,
            tonumber(leaseUntil) or (
                now + Internal.BUMP_ACTION_LEASE_TIMEOUT_MS
            )
        )
        if options and options.keepManagedUseless ~= nil then
            modData.PNC_BumpKeepUseless =
                options.keepManagedUseless == true
        end
        if options and options.nonCombat ~= nil then
            modData.PNC_BumpNonCombat = options.nonCombat == true
        end
        Internal.applyBumpLeaseBodyMode(zombie)
        return true, "bump_maintained"
    end
    return Animation.PlayBump(
        zombie,
        record,
        bumpType,
        {
            leaseUntil = leaseUntil,
            sceneId = options and options.sceneId or nil,
            sceneRevision = options
                and options.sceneRevision or nil,
            keepManagedUseless = options
                and options.keepManagedUseless,
            nonCombat = options and options.nonCombat,
        }
    )
end

function Animation.FinishBump(zombie, forceIdle, owner)
    local modData
    local record
    local sessionID
    local ownerSessionID
    if not zombie then
        return
    end
    modData = zombie.getModData and zombie:getModData() or nil
    record = PNC.Registry and PNC.Registry.FindRecordByZombie
        and PNC.Registry.FindRecordByZombie(zombie) or nil
    sessionID = modData and tostring(
        modData.PNC_ChoreographyAnimationSession or "") or ""
    ownerSessionID = type(owner) == "table" and tostring(
        owner.sessionId or owner.ownerSessionId or "") or ""
    if sessionID ~= "" and ownerSessionID ~= sessionID then
        if PNC.ActorControl and PNC.ActorControl.NoteBlocked then
            PNC.ActorControl.NoteBlocked(
                record,
                "animation_finish",
                "choreography_writer_blocked:animation_finish"
            )
        end
        return false
    end
    if AnimationTrace and AnimationTrace.MarkFinishing then
        AnimationTrace.MarkFinishing(
            zombie,
            "finish_before"
        )
    end
    if Diagnostics and Diagnostics.SeatingAuditEnabled == true
        and Diagnostics.LogSeatingAudit
    then
        Diagnostics.LogSeatingAudit("bump_finish", {
            "bodyId=" .. tostring(modData and (
                modData.PNC_UUID or modData.PNC_NPC_ID
            ) or ""),
            "bodyAction=" .. tostring(zombie.getActionStateName
                and zombie:getActionStateName() or ""),
            "bumpType=" .. tostring(modData
                and modData.PNC_BumpRequestedType or ""),
            "forceIdle=" .. tostring(forceIdle == true),
        })
    end
    if zombie.setBumpType then
        -- Clear BumpType immediately so idle/to_bumped.xml cannot bounce the
        -- body back into bumped on the very next frame after to_idle.xml fires.
        zombie:setBumpType("")
    end
    if zombie.setBumpDone then
        zombie:setBumpDone(true)
    end
    if zombie.setVariable then
        -- BumpedState must observe both completion flags during its next
        -- ActionContext update. Clearing BumpAnimFinished in this same tick
        -- leaves the body permanently in the bumped action state.
        zombie:setVariable("BumpDone", true)
        zombie:setVariable("BumpAnimFinished", true)
    end
    local now = Core and Core.Now and Core.Now() or 0
    if modData then
        modData.PNC_BumpReleasePending = true
        modData.PNC_BumpReleaseAt = now
        modData.PNC_BumpReleaseHardRetries = nil
        modData.PNC_BumpActionLease = true
        modData.PNC_BumpKeepUseless = false
        modData.PNC_BumpActionLeaseUntil = now
            + Internal.BUMP_RELEASE_HARD_TIMEOUT_MS + 250
    end
    if AnimationTrace and AnimationTrace.Sample then
        AnimationTrace.Sample(
            zombie,
            "finish_after",
            nil,
            true
        )
    end
end

function Animation.ForceRecoverBumped(zombie)
    if not zombie then return false end
    if zombie.setBumpType then
        zombie:setBumpType("")
    end
    if zombie.setBumpDone then
        zombie:setBumpDone(true)
    end
    if zombie.setVariable then
        zombie:setVariable("BumpDone", true)
        zombie:setVariable("BumpAnimFinished", true)
    end
    if zombie.reportEvent then
        zombie:reportEvent("ActiveAnimFinishing")
    end
    Internal.setManagedUseless(zombie, false, true)
    if zombie.changeState
        and ZombieIdleState
        and ZombieIdleState.instance
    then
        zombie:changeState(ZombieIdleState.instance())
    end
    return Internal.getActionStateName(zombie) ~= "bumped"
end

function Animation.PumpBumpRelease(zombie, now)
    local modData
    local releaseAt
    local actionState
    local contextState
    if not zombie then
        return false
    end
    modData = zombie.getModData and zombie:getModData() or nil
    if not modData or modData.PNC_BumpReleasePending ~= true then
        return false
    end
    -- Let BumpedState observe the completion variables and run its normal
    -- exit before restoring PNC's otherwise-useless human shell mode.
    Internal.applyBumpLeaseBodyMode(zombie)
    now = tonumber(now) or Core and Core.Now and Core.Now() or 0
    releaseAt = tonumber(modData.PNC_BumpReleaseAt) or now
    if zombie.setBumpDone then
        zombie:setBumpDone(true)
    end
    if zombie.setVariable then
        zombie:setVariable("BumpDone", true)
        zombie:setVariable("BumpAnimFinished", true)
    end
    actionState = Internal.getActionStateName(zombie)
    contextState = LiveBodyControl
        and LiveBodyControl.GetActionContextStateName
        and LiveBodyControl.GetActionContextStateName(zombie)
        or actionState
    if (now - releaseAt) < Internal.BUMP_RELEASE_SETTLE_MS
        or (
            actionState == "bumped"
            and (now - releaseAt) < Internal.BUMP_RELEASE_HARD_TIMEOUT_MS
        )
    then
        if AnimationTrace and AnimationTrace.Sample then
            AnimationTrace.Sample(
                zombie,
                "release_wait",
                now
            )
        end
        return true
    end
    -- A native window/fence handoff can leave the Java ActionContext in
    -- climbwindow/climbfence even after the PNC bump completion latches have
    -- fired. Clearing only BumpType does not leave that context, so the NPC
    -- keeps rendering the passage pose until something physically bumps it.
    if LiveBodyControl
        and LiveBodyControl.ResetNativePassageActionContext
        and LiveBodyControl.IsNativePassageState
        and (
            LiveBodyControl.IsNativePassageState(actionState)
            or LiveBodyControl.IsNativePassageState(contextState)
        )
    then
        if LiveBodyControl.ResetNativePassageActionContext(zombie) then
            if Core and Core.LogWarn then
                Core.LogWarn(
                    "[PNC][ANIM] native_passage_action_context_recovered"
                        .. " action=" .. tostring(contextState)
                        .. " requested=" .. tostring(
                            modData.PNC_BumpRequestedType or ""
                        )
                        .. " ageMs=" .. tostring(now - releaseAt)
                )
            end
            actionState = Internal.getActionStateName(zombie)
        end
    end
    -- BumpedState occasionally misses both completion latches after a native
    -- path/traversal handoff. Waiting forever leaves the NPC frozen in a
    -- mid-swing or climbing pose. Past the grace window, clear the selector
    -- and force only this demonstrably stuck action back to idle.
    if actionState == "bumped"
        and (now - releaseAt) >= Internal.BUMP_RELEASE_HARD_TIMEOUT_MS
    then
        local retries = (tonumber(modData.PNC_BumpReleaseHardRetries) or 0) + 1
        modData.PNC_BumpReleaseHardRetries = retries
        if Diagnostics and Diagnostics.SeatingAuditEnabled == true
            and Diagnostics.LogSeatingAudit
        then
            Diagnostics.LogSeatingAudit("bump_release_recovered", {
                "bodyId=" .. tostring(modData.PNC_UUID
                    or modData.PNC_NPC_ID or ""),
                "bodyAction=" .. actionState,
                "requested=" .. tostring(
                    modData.PNC_BumpRequestedType or ""
                ),
                "ageMs=" .. tostring(now - releaseAt),
                "retry=" .. tostring(retries),
            })
        end
        local exited = Animation.ForceRecoverBumped(zombie)
        if retries == 1 and Core and Core.LogWarn then
            Core.LogWarn(
                "bump_release_recovered action=bumped requested="
                    .. tostring(modData.PNC_BumpRequestedType or "")
            )
        end
        actionState = Internal.getActionStateName(zombie)
        if not exited and actionState == "bumped" and retries < 4 then
            modData.PNC_BumpKeepUseless = false
            modData.PNC_BumpActionLeaseUntil = now + 250
            return true
        end
    end
    -- BumpedState.exit owns clearing BumpAnimFinished and BumpType. This
    -- fallback only normalizes a body that has already left that state.
    if zombie.setBumpType then
        zombie:setBumpType("")
    end
    modData.PNC_BumpReleasePending = nil
    modData.PNC_BumpReleaseAt = nil
    modData.PNC_BumpReleaseHardRetries = nil
    modData.PNC_BumpActionLease = nil
    modData.PNC_BumpActionLeaseUntil = nil
    modData.PNC_BumpActionLeaseStartedAt = nil
    modData.PNC_BumpRequestedType = nil
    modData.PNC_BumpKeepUseless = nil
    modData.PNC_BumpNonCombat = nil
    if Diagnostics and Diagnostics.SeatingAuditEnabled == true
        and Diagnostics.LogSeatingAudit
    then
        Diagnostics.LogSeatingAudit("bump_release_complete", {
            "bodyId=" .. tostring(modData.PNC_UUID
                or modData.PNC_NPC_ID or ""),
            "bodyAction=" .. actionState,
            "ageMs=" .. tostring(now - releaseAt),
        })
    end
    if AnimationTrace and AnimationTrace.End then
        AnimationTrace.End(
            zombie,
            "release_complete",
            now
        )
    end
    return false
end
