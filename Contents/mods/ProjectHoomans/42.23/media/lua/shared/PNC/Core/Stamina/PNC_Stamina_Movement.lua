--[[
    PNC Stamina Movement
    Tracks locomotion exhaustion, movement drain, and the short sprint breather
    used by fake locomotion and combat retreat spacing.
]]

PNC = PNC or {}
PNC.Stamina = PNC.Stamina or {}

local Stamina = PNC.Stamina
local Core = PNC.Core
local Const = PNC.Const

local function clamp(value, minValue, maxValue)
    local numeric = tonumber(value) or minValue
    if numeric < minValue then
        return minValue
    end
    if numeric > maxValue then
        return maxValue
    end
    return numeric
end

local function ensureRuntime(record)
    local runtime
    if not record then
        return nil
    end
    record.runtime = record.runtime or {}
    runtime = record.runtime
    runtime.moveExhausted = runtime.moveExhausted == true
    runtime.moveExhaustedProfileKey = runtime.moveExhaustedProfileKey or nil
    runtime.sprintSlowUntil = tonumber(runtime.sprintSlowUntil) or 0
    runtime.staminaRecoveryMode = runtime.staminaRecoveryMode or nil
    return runtime
end

local function getThresholds(requestedMode)
    requestedMode = tostring(requestedMode or "walk")
    if requestedMode == "crawl" then
        return Const.STAMINA_MOVE_CRAWL_PAUSE, Const.STAMINA_MOVE_CRAWL_RESUME
    end
    if requestedMode == "sneak" or requestedMode == "recovery_walk" or requestedMode == "recovery_sneak" then
        return Const.STAMINA_MOVE_RECOVERY_PAUSE, Const.STAMINA_MOVE_RECOVERY_RESUME
    end
    return Const.STAMINA_MOVE_EXHAUST_PAUSE, Const.STAMINA_MOVE_EXHAUST_RESUME
end

local function resolveExhaustedProfile(requestedMode, staminaMode, now, runtime)
    requestedMode = tostring(requestedMode or "walk")
    staminaMode = tostring(staminaMode or "travel")
    if requestedMode == "crawl" then
        return "crawl"
    end
    if requestedMode == "sneak" then
        return "recovery_sneak"
    end
    if requestedMode == "limp" then
        return "recovery_limp"
    end
    if requestedMode == "run" then
        runtime.sprintSlowUntil = math.max(tonumber(runtime.sprintSlowUntil) or 0, now + Const.STAMINA_SPRINT_BREATHER_MS)
        -- Exhaustion may slow a run, but it must not invent stealth posture.
        -- Sneak remains reserved for an explicit owner-follow or journey
        -- avoidance request.
        return staminaMode == "sneak"
            and "recovery_sneak"
            or "recovery_walk"
    end
    return "recovery_walk"
end

local function getDrainPerSecond(profileKey)
    profileKey = tostring(profileKey or "walk")
    if profileKey == "run" then
        return Const.STAMINA_MOVE_DRAIN_RUN
    end
    if profileKey == "sneak" then
        return Const.STAMINA_MOVE_DRAIN_SNEAK
    end
    if profileKey == "crawl" then
        return Const.STAMINA_MOVE_DRAIN_CRAWL
    end
    if profileKey == "recovery_walk" then
        return Const.STAMINA_MOVE_DRAIN_RECOVERY_WALK
    end
    if profileKey == "recovery_sneak" then
        return Const.STAMINA_MOVE_DRAIN_RECOVERY_SNEAK
    end
    if profileKey == "limp" or profileKey == "recovery_limp" then
        return Const.STAMINA_MOVE_DRAIN_RECOVERY_WALK
    end
    return Const.STAMINA_MOVE_DRAIN_WALK
end

function Stamina.BuildMovementProfile(record, requestedMode, options)
    local runtime = ensureRuntime(record)
    local now = tonumber(options and options.now) or Core.Now()
    local ratio = Stamina.GetRatio(record)
    local pauseRatio
    local resumeRatio
    local staminaMode
    local moveExhausted
    local profileKey

    requestedMode = tostring(requestedMode or "walk")
    staminaMode = tostring(options and options.staminaMode or "travel")
    pauseRatio, resumeRatio = getThresholds(requestedMode)
    moveExhausted = runtime and runtime.moveExhausted == true or false

    if moveExhausted and ratio >= resumeRatio then
        moveExhausted = false
        if runtime then
            runtime.moveExhausted = false
            runtime.moveExhaustedProfileKey = nil
        end
    elseif (not moveExhausted) and ratio <= pauseRatio then
        moveExhausted = true
        if runtime then
            runtime.moveExhausted = true
        end
    end

    if requestedMode == "run" and (tonumber(runtime and runtime.sprintSlowUntil or 0) or 0) > now then
        profileKey = staminaMode == "sneak" and "recovery_sneak" or "recovery_walk"
        moveExhausted = true
        if runtime then
            runtime.moveExhausted = true
            runtime.moveExhaustedProfileKey = profileKey
        end
    elseif moveExhausted then
        profileKey = resolveExhaustedProfile(requestedMode, staminaMode, now, runtime or {})
        if runtime then
            runtime.moveExhaustedProfileKey = profileKey
        end
    else
        profileKey = requestedMode
    end

    if runtime then
        runtime.staminaRecoveryMode = options and options.moving and staminaMode or nil
    end

    return {
        requestedMode = requestedMode,
        profileKey = profileKey,
        staminaMode = staminaMode,
        ratio = ratio,
        pauseRatio = pauseRatio,
        resumeRatio = resumeRatio,
        moveExhausted = moveExhausted,
    }
end

function Stamina.ApplyMovementDrain(record, elapsedSeconds, zombie)
    local stamina = record and record.stamina or nil
    local runtime = ensureRuntime(record)
    local lane = runtime and runtime.pathing or nil
    local profileKey
    local staminaMode
    local drainPerSecond
    local drain

    if not stamina or not lane then
        return 0, false
    end
    if lane.phase ~= "requested" and lane.phase ~= "active" then
        if runtime then
            runtime.staminaRecoveryMode = runtime.target and "combat_close" or nil
        end
        return 0, false
    end
    -- A movement intent is not physical movement. In MP the server may keep a
    -- delegated lane active while the visible client body is blocked or has
    -- not yet acquired zombie ownership. Drain only after PathService observes
    -- actual coordinate progress.
    local now = Core and Core.Now and Core.Now() or 0
    local lastPhysicalMoveAt =
        tonumber(lane.lastPhysicalMoveAt) or 0
    local progressLeaseMs = math.max(
        100,
        tonumber(Const.STAMINA_MOVE_PROGRESS_LEASE_MS) or 750
    )
    if lastPhysicalMoveAt <= 0
        or now - lastPhysicalMoveAt > progressLeaseMs
    then
        if runtime then
            runtime.staminaRecoveryMode =
                runtime.target and "combat_close" or nil
        end
        return 0, false
    end

    profileKey = tostring(lane.profileKey or lane.resolvedMode or lane.mode or "walk")
    if zombie and type(zombie.isRunning) == "function" and zombie:isRunning() == true then
        profileKey = "run"
    end
    staminaMode = tostring(lane.staminaMode or "travel")
    local encRatio = tonumber(stamina.encumbranceRatio) or 0
    local heavyEncumbered = encRatio >= 1.25
    local exhausted = runtime and runtime.moveExhausted == true or false
    local isWalkProfile = profileKey == "walk"
        or profileKey == "recovery_walk"
        or profileKey == "limp"
        or profileKey == "recovery_limp"
    local isRecoveryProfile = profileKey == "recovery_walk"
        or profileKey == "recovery_sneak"
        or profileKey == "recovery_limp"
        or staminaMode == "combat_retreat"
        or (runtime and runtime.staminaRecoveryMode == "retreat")

    -- Vanilla Build 42 parity + recovery retreat guarantee:
    -- Normal unencumbered walking and non-running recovery/retreat walking
    -- never drain stamina; Stamina.Update handles recovery so an exhausted
    -- NPC backing away from zombies actually regains stamina instead of
    -- staying pinned at 0.
    if profileKey ~= "run"
        and isRecoveryProfile
        and not heavyEncumbered
    then
        if runtime.staminaRecoveryMode ~= "retreat" then
            runtime.staminaRecoveryMode = "move_recovery"
        end
        return 0, false
    end
    if isWalkProfile and not heavyEncumbered and not exhausted
        and staminaMode ~= "combat_close"
    then
        runtime.staminaRecoveryMode = staminaMode
        return 0, false
    end

    drainPerSecond = getDrainPerSecond(profileKey)
    if isWalkProfile and heavyEncumbered and not exhausted then
        drainPerSecond = math.max(1.2, drainPerSecond * 0.6)
    end
    if staminaMode == "combat_close" then
        drainPerSecond = drainPerSecond + 1.0
    elseif staminaMode == "combat_retreat" and profileKey == "run" then
        drainPerSecond = drainPerSecond + 1.5
    elseif staminaMode == "crawl" then
        drainPerSecond = math.max(0.5, drainPerSecond - 0.2)
    end
    if exhausted then
        drainPerSecond = math.max(0.5, drainPerSecond * 0.55)
        runtime.staminaRecoveryMode = "move_recovery"
    else
        runtime.staminaRecoveryMode = staminaMode
    end
    local cache = runtime and runtime.staminaDerivedCache or nil
    drainPerSecond = drainPerSecond
        * (tonumber(stamina.encumbranceDrainMultiplier) or 1)
        * (cache and tonumber(cache.traitDrainMult) or 1)

    drain = math.max(0, drainPerSecond * math.max(0, tonumber(elapsedSeconds) or 0))
    stamina.current = clamp((tonumber(stamina.current) or 0) - drain, 0, tonumber(stamina.max) or 100)
    if drain > 0 then
        stamina.visibleUntil = math.max(
            tonumber(stamina.visibleUntil) or 0,
            now + (tonumber(Const.STAMINA_VISIBLE_MS) or 4000)
        )
    end
    return drain, drain > 0
end
