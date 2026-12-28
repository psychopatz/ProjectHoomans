-- Throttled body maintenance and engine-ownership policy.

local LiveBodyControl = PNC.LiveBodyControl
local Internal = LiveBodyControl.Internal
local Core = PNC.Core
local BODY_MAINTENANCE_INTERVAL_MS = 500
local ORPHAN_ANIM_GRACE_MS = 2500
local NEXT_AUDIO_SUPPRESSION_AT = setmetatable({}, { __mode = "k" })
local NEXT_BODY_MAINTENANCE_AT = setmetatable({}, { __mode = "k" })
local LAST_KEEP_ENGINE_ACTIVE = setmetatable({}, { __mode = "k" })
local ORPHAN_ANIM_SINCE = setmetatable({}, { __mode = "k" })

local function hasAnimVarsActive(zombie)
    if not zombie then return false end
    if zombie.getVariableBoolean then
        local ok, v = pcall(zombie.getVariableBoolean, zombie, "PNC_AnimActive")
        if ok and v == true then return true end
    end
    if zombie.getVariableString then
        local ok, s = pcall(zombie.getVariableString, zombie, "PNC_AnimActive")
        if ok and tostring(s or "") == "true" then return true end
    end
    return false
end

local function hasLegitimateAnimVarOwner(zombie, record, now)
    local runtime = type(record) == "table" and record.runtime or nil
    if type(runtime) == "table" then
        if runtime.choreographyOverride ~= nil then return true end
        if runtime.animationScene ~= nil then return true end
        if runtime.facilityActivity ~= nil then return true end
        if runtime.roamingSeat ~= nil then return true end
        if type(runtime.companionMirrorSit) == "table"
            and runtime.companionMirrorSit.active == true
        then
            return true
        end
        if type(runtime.secondaryChannel) == "table"
            and type(runtime.secondaryChannel.secondaryState) == "string"
            and runtime.secondaryChannel.secondaryState ~= ""
        then
            return true
        end
        if type(runtime.presentationAnim) == "table"
            and now <= (tonumber(runtime.presentationAnim.expiresAt) or 0)
        then
            return true
        end
    end
    local choreo = PNC and PNC.Choreography or nil
    if choreo and choreo.Override and type(choreo.Override.IsOwned) == "function"
        and record and choreo.Override.IsOwned(record) == true
    then
        return true
    end
    -- Dedicated MP client visual sync owns P2P choreography on remote bodies.
    if choreo and choreo.ClientVisualSync
        and type(choreo.ClientVisualSync.HasActiveForBody) == "function"
        and choreo.ClientVisualSync.HasActiveForBody(zombie) == true
    then
        return true
    end
    return false
end

function LiveBodyControl.SweepOrphanedAnimVars(zombie, record, now, immediate)
    if not zombie then return false, "no_body" end
    if not hasAnimVarsActive(zombie) then
        ORPHAN_ANIM_SINCE[zombie] = nil
        return false, "clean"
    end
    now = tonumber(now) or (Core and Core.Now and Core.Now() or 0)
    if not record then
        local modData = zombie.getModData and zombie:getModData() or nil
        local id = modData and (modData.PNC_ID or modData.pncId) or nil
        if id and PNC and PNC.Registry and type(PNC.Registry.Get) == "function" then
            record = PNC.Registry.Get(id)
        end
    end
    if hasLegitimateAnimVarOwner(zombie, record, now) then
        ORPHAN_ANIM_SINCE[zombie] = nil
        return false, "owned"
    end
    local since = tonumber(ORPHAN_ANIM_SINCE[zombie])
    if not since and immediate ~= true then
        ORPHAN_ANIM_SINCE[zombie] = now
        return false, "orphan_grace"
    end
    if immediate ~= true and (now - since) < ORPHAN_ANIM_GRACE_MS then
        return false, "orphan_grace"
    end

    local driver = PNC and PNC.AnimationDriver or nil
    if driver and type(driver.ClearAnimVars) == "function" then
        pcall(driver.ClearAnimVars, zombie)
    elseif zombie.clearVariable then
        pcall(zombie.clearVariable, zombie, "PNC_AnimActive")
        pcall(zombie.clearVariable, zombie, "PNC_AnimStyle")
        pcall(zombie.clearVariable, zombie, "PNC_AnimRole")
        pcall(zombie.clearVariable, zombie, "PNC_AnimPhase")
    end
    if zombie.setUseless then pcall(zombie.setUseless, zombie, false) end
    if zombie.setCollidable then pcall(zombie.setCollidable, zombie, true) end
    if zombie.setSolid then pcall(zombie.setSolid, zombie, true) end
    ORPHAN_ANIM_SINCE[zombie] = nil
    local actorID = record and record.id or "?"
    print("[PNC][WATCHGUARD] recovered orphaned NPC AnimVars actor="
        .. tostring(actorID) .. " elapsedMs=" .. tostring(since and (now - since) or 0))
    return true, "watchguard_cleared_orphan_npc_anim_vars"
end

-- One-click / programmatic failsafe: unconditionally clears active choreography,
-- seating leases, AnimVars, and engine lock flags on an NPC.
function LiveBodyControl.ForceRecover(record, zombie, reason)
    if not record and not zombie then return false, "no_actor" end
    reason = tostring(reason or "manual_force_recover")
    local actorID = record and record.id or nil
    if not zombie and actorID and PNC and PNC.Registry
        and type(PNC.Registry.GetLiveZombie) == "function"
    then
        zombie = PNC.Registry.GetLiveZombie(actorID)
    end
    if actorID and PNC and PNC.Choreography and PNC.Choreography.Authority
        and type(PNC.Choreography.Authority.InterruptActor) == "function"
    then
        pcall(PNC.Choreography.Authority.InterruptActor, actorID, reason)
    end
    local runtime = type(record) == "table" and record.runtime or nil
    if type(runtime) == "table" then
        if runtime.facilityActivity and PNC and PNC.FacilityJobs
            and type(PNC.FacilityJobs.Stop) == "function"
        then
            pcall(PNC.FacilityJobs.Stop, record, reason)
        end
        if runtime.roamingSeat and PNC and PNC.AutonomyExecutors
            and PNC.AutonomyExecutors.RoamingSeat
            and type(PNC.AutonomyExecutors.RoamingSeat.Stop) == "function"
        then
            pcall(PNC.AutonomyExecutors.RoamingSeat.Stop, record, zombie, reason)
        end
        if runtime.companionMirrorSit and runtime.companionMirrorSit.active == true
            and PNC and PNC.BehaviorCompanion and PNC.BehaviorCompanion.Internal
            and PNC.BehaviorCompanion.Internal.MirrorSit
            and type(PNC.BehaviorCompanion.Internal.MirrorSit.Stop) == "function"
        then
            pcall(PNC.BehaviorCompanion.Internal.MirrorSit.Stop, record, zombie, reason)
        end
        runtime.choreographyOverride = nil
        runtime.animationScene = nil
    end
    if zombie then
        local driver = PNC and PNC.AnimationDriver or nil
        if driver and type(driver.ClearAnimVars) == "function" then
            pcall(driver.ClearAnimVars, zombie)
        elseif zombie.clearVariable then
            pcall(zombie.clearVariable, zombie, "PNC_AnimActive")
            pcall(zombie.clearVariable, zombie, "PNC_AnimStyle")
            pcall(zombie.clearVariable, zombie, "PNC_AnimRole")
            pcall(zombie.clearVariable, zombie, "PNC_AnimPhase")
        end
        if zombie.setUseless then pcall(zombie.setUseless, zombie, false) end
        if zombie.setCollidable then pcall(zombie.setCollidable, zombie, true) end
        if zombie.setSolid then pcall(zombie.setSolid, zombie, true) end
        ORPHAN_ANIM_SINCE[zombie] = nil
    end
    print("[PNC][WATCHGUARD] force-recovered actor=" .. tostring(actorID or "?")
        .. " reason=" .. reason)
    return true, "watchguard_force_recovered"
end

function LiveBodyControl.MaintainHumanizedBody(
    zombie,
    now,
    keepEngineMovementActive,
    force
)
    local modData
    local nextAudioAt
    local nextMaintenanceAt
    local actionLeaseActive
    local actionState
    if not zombie then return false end
    now = tonumber(now) or (Core and Core.Now and Core.Now() or 0)
    modData = zombie.getModData and zombie:getModData() or nil
    actionState = LiveBodyControl.GetActionStateName(zombie)
    actionLeaseActive = Internal.hasBumpActionLease(zombie, now)
        or Internal.hasNativeGetUpLease(zombie, now)
        or keepEngineMovementActive == true
            and (Internal.GROUNDED_STATES[actionState] == true
                or Internal.GETUP_STATES[actionState] == true)
    if LAST_KEEP_ENGINE_ACTIVE[zombie]
        ~= (keepEngineMovementActive == true)
    then
        force = true
    end
    nextMaintenanceAt = tonumber(NEXT_BODY_MAINTENANCE_AT[zombie]) or 0
    if force == true or now >= nextMaintenanceAt then
        if actionLeaseActive then
            Internal.applyActionLeaseSafeguards(zombie, modData)
        else
            LiveBodyControl.ApplyHumanizedBodyFlags(
                zombie,
                keepEngineMovementActive
            )
        end
        LiveBodyControl.SweepOrphanedAnimVars(zombie, nil, now, false)
        NEXT_BODY_MAINTENANCE_AT[zombie] =
            now + BODY_MAINTENANCE_INTERVAL_MS
        LAST_KEEP_ENGINE_ACTIVE[zombie] = keepEngineMovementActive == true
    end
    nextAudioAt = tonumber(NEXT_AUDIO_SUPPRESSION_AT[zombie]) or 0
    if now >= nextAudioAt then
        LiveBodyControl.SuppressZombieSounds(zombie)
        NEXT_AUDIO_SUPPRESSION_AT[zombie] =
            now + Internal.SUPPRESSION_AUDIO_COOLDOWN_MS
    end
    return true
end

function LiveBodyControl.ShouldKeepEngineMovementActive(record, zombie)
    local runtime = record and record.runtime or nil
    local navigation = runtime and runtime.localNavigation or nil
    local attackAction = runtime and runtime.attackAction or nil
    local treatment = runtime and runtime.selfTreatment or nil
    local medicalCare = runtime and runtime.medicalCare or nil
    local modData = zombie and zombie.getModData and zombie:getModData() or nil
    local now = Core and Core.Now and Core.Now() or 0
    -- A pending bump release (or an expired bump lease still sitting in
    -- bumped) MUST keep ActionContext useful until the engine evaluates
    -- zombie/bumped/to_idle.xml, even if a stationary presentation (e.g.
    -- LivingRoom/seat) has already claimed the record.
    if modData and modData.PNC_BumpReleasePending == true then
        return true
    end
    if modData and modData.PNC_BumpActionLease == true
        and now > (tonumber(modData.PNC_BumpActionLeaseUntil) or now)
    then
        local actionState = LiveBodyControl.GetActionStateName(zombie)
        local bumpType = zombie and zombie.getBumpType
            and tostring(zombie:getBumpType() or "") or ""
        if (actionState == "bumped" or bumpType ~= "")
            and PNC.Animation and PNC.Animation.FinishBump
        then
            PNC.Animation.FinishBump(zombie, true)
            return true
        end
    end
    -- A stationary presentation is stronger than a stale native movement
    -- lease. Combat is an explicit override; otherwise the resolved owner
    -- keeps the managed carrier useless to the vanilla brain.
    if LiveBodyControl.ResolveStationaryPresentation
        and LiveBodyControl.ResolveStationaryPresentation(record, now)
    then
        return false
    end
    if Internal.hasNativeGetUpLease(zombie, now) then return true end
    if modData and modData.PNC_PlayerHitReactionUntil ~= nil then
        if now <= (tonumber(modData.PNC_PlayerHitReactionUntil) or 0)
            and not Internal.intentionallyGrounded(record)
        then
            return true
        end
        modData.PNC_PlayerHitReactionUntil = nil
    end
    if Core and Core.IsAuthority and not Core.IsAuthority() then
        local actionState = LiveBodyControl.GetActionStateName(zombie)
        if not Internal.intentionallyGrounded(record)
            and (Internal.GROUNDED_STATES[actionState] == true
                or Internal.GETUP_STATES[actionState] == true)
        then
            return true
        end
    end
    if LiveBodyControl.HasNativeMovementLease(zombie, now) then return true end
    if modData and modData.PNC_BumpActionLease == true then
        if now <= (tonumber(modData.PNC_BumpActionLeaseUntil) or now) then
            return modData.PNC_BumpKeepUseless ~= true
        end
        local actionState = LiveBodyControl.GetActionStateName(zombie)
        local bumpType = zombie and zombie.getBumpType
            and tostring(zombie:getBumpType() or "") or ""
        if (actionState == "bumped" or bumpType ~= "")
            and PNC.Animation and PNC.Animation.FinishBump
        then
            PNC.Animation.FinishBump(zombie, true)
            return true
        end
        modData.PNC_BumpActionLease = nil
        modData.PNC_BumpActionLeaseUntil = nil
        modData.PNC_BumpActionLeaseStartedAt = nil
        modData.PNC_BumpRequestedType = nil
        modData.PNC_BumpKeepUseless = nil
        modData.PNC_BumpNonCombat = nil
    end
    if Core and Core.IsAuthority and not Core.IsAuthority() then return false end
    if attackAction and now < (tonumber(attackAction.finishAt) or 0) then
        return true
    end
    if treatment and treatment.phase == "bandaging" then return true end
    if medicalCare and medicalCare.phase == "treating" then return true end
    if not navigation
        or navigation.provider ~= "engine_path"
        or navigation.nativeActive ~= true
    then
        return false
    end
    return navigation.controllerMode ~= "behavior2_move"
end
