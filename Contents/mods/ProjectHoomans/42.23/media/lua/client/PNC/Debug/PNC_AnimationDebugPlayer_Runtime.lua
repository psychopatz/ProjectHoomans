-- PNC_AnimationDebugPlayer_Runtime.lua
-- Preview state queries, pose-hold controls, maintenance, and runtime telemetry.

local Player = PNC.AnimationDebugPlayer
local Internal = Player.Internal
local Equipment = Internal.Equipment
local Track = Internal.Track
local Conditions = Internal.Conditions
local Animation = Internal.Animation
local nowMillis = Internal.nowMillis
local topologyName = Internal.topologyName
local isPipelineMode = Internal.isPipelineMode
local activeTrack = Internal.activeTrack

function Player.IsPreviewing(bodyOrId)
    local active = Player.active
    if not active then return false end
    if type(bodyOrId) == "string"
        or type(bodyOrId) == "number"
    then
        return active.npcId == tostring(bodyOrId)
    end
    return active.body == bodyOrId
end

function Player.IsHoldPoseEnabled()
    return Player.holdPose == true
end

function Player.SetHoldPose(enabled)
    Player.holdPose = enabled == true
    if Player.active then
        Player.active.holdPose = Player.holdPose
        if not Player.holdPose and Player.active.poseHeld then
            local active = Player.active
            local track = activeTrack(active)
            local duration = track and Track.duration(track) or 0
            if track
                and Track.setTime(track, 0)
                and Track.setPlaying(track, true)
            then
                active.poseHeld = false
                active.holdTime = nil
                active.trackDuration = duration
            end
        end
    end
    return Player.holdPose
end

function Player.HoldCurrentFrame()
    local active = Player.active
    if not active then return false, "nothing_playing" end
    if isPipelineMode(active.mode) then
        return false, "pipeline_pose_hold_unsupported"
    end
    return Track.hold(active)
end

function Player.IsRangedOverrideActive()
    return Player.active ~= nil and Player.active.equipmentSnapshot ~= nil
end

function Player.ToggleRangedWeapon()
    local active = Player.active
    local ok
    local reason
    if not active then return false, "nothing_playing" end
    if active.equipmentSnapshot then
        Equipment.restore(active)
        Player.forceRanged = false
        return false, "temporary_ranged_restored"
    end
    ok, reason = Equipment.applyRanged(active)
    if ok then Player.forceRanged = true end
    return ok, reason
end

function Player.Maintain(body, now)
    local active = Player.active
    if not active or active.body ~= body then return false end
    if body.isDead and body:isDead() then
        Player.Stop("body_dead")
        return false
    end
    -- Pipeline previews use the same topology contract as Bandits: useless in
    -- SP, useful in MP while ActionContext advances. Direct/raw clip playback
    -- has no bump lease and therefore keeps the body useful explicitly.
    if not isPipelineMode(active.mode) and body.setUseless then
        body:setUseless(false)
    end
    Conditions.mark(active)
    Track.maintain(active)
    if isPipelineMode(active.mode)
        and Animation
        and Animation.PumpBumpRelease
    then
        Animation.PumpBumpRelease(body, now or nowMillis())
    end
    Player.Observe(now)
    return true
end

function Player.Observe(now)
    local active = Player.active
    if not active then return false end
    now = tonumber(now) or nowMillis()
    local age = now - (tonumber(active.startedAt) or now)
    local stage = tonumber(active.observationStage) or 0
    local threshold = stage == 0 and 100
        or stage == 1 and 450
        or nil
    if not threshold or age < threshold then return false end
    active.observationStage = stage + 1
    local runtime = Player.Runtime()
    print("[PNC][ANIMPLAYER] observe"
        .. tostring(active.observationStage)
        .. " age=" .. tostring(math.max(0, age)) .. "ms"
        .. " npc=" .. tostring(active.npcId)
        .. " mode=" .. tostring(active.mode)
        .. " requested=" .. tostring(active.entry.anim or "-")
        .. " action=" .. tostring(runtime.actionState or "-")
        .. " animState=" .. tostring(runtime.animationState or "-")
        .. " bump=" .. tostring(runtime.bumpType or "-")
        .. " track=" .. tostring(runtime.track or "-")
        .. " time=" .. tostring(runtime.trackTime or "-")
        .. " weight=" .. tostring(runtime.trackWeight or "-"))
    return true
end

function Player.Runtime()
    local active = Player.active
    local body = active and active.body or nil
    return {
        topology = topologyName(),
        active = active ~= nil,
        npcId = active and active.npcId or nil,
        mode = active and active.mode or nil,
        node = active and active.entry and active.entry.node or nil,
        requestedState = active
            and active.entry
            and active.entry.state
            or nil,
        requestedClip = active
            and active.entry
            and active.entry.anim
            or nil,
        actionState = body
            and body.getCurrentActionContextStateName
            and tostring(
                body:getCurrentActionContextStateName() or ""
            )
            or "",
        previousActionState = body
            and body.getPreviousActionContextStateName
            and tostring(
                body:getPreviousActionContextStateName() or ""
            )
            or "",
        animationState = body
            and body.getAnimationStateName
            and tostring(body:getAnimationStateName() or "")
            or "",
        -- AdvancedAnimator is a non-table Java userdata in Build 42.19.
        -- Its public Java methods are intentionally not indexed from Lua.
        advancedState = "not Lua-exposed",
        bumpType = body
            and body.getBumpType
            and tostring(body:getBumpType() or "")
            or "",
        track = body
            and body.dbgGetAnimTrackName
            and tostring(body:dbgGetAnimTrackName(0, 0) or "")
            or "",
        trackTime = body
            and body.dbgGetAnimTrackTime
            and tonumber(body:dbgGetAnimTrackTime(0, 0))
            or nil,
        trackWeight = body
            and body.dbgGetAnimTrackWeight
            and tonumber(body:dbgGetAnimTrackWeight(0, 0))
            or nil,
        trackDuration = active and active.trackDuration or nil,
        trackSource = active and active.trackSource or nil,
        poseHeld = active and active.poseHeld == true or false,
        holdPose = active and active.holdPose == true or Player.holdPose == true,
        rangedOverride = active and active.equipmentOverride or nil,
        equipmentFailure = active and active.equipmentFailure or nil,
        trackFrame = body
            and body.dbgGetAnimTrackTime
            and math.max(
                0,
                math.floor(
                    (
                        tonumber(
                            body:dbgGetAnimTrackTime(0, 0)
                        ) or 0
                    ) * 30 + 0.0001
                )
            )
            or nil,
        useless = body
            and body.isUseless
            and body:isUseless() == true
            or false,
        result = Player.lastResult,
        skippedSelectors = active
            and active.skippedSelectors
            or {},
    }
end

function Player.Dump()
    local active = Player.active
    local runtime = Player.Runtime()
    print("[PNC][ANIMPLAYER] topology="
        .. tostring(runtime.topology)
        .. " npc=" .. tostring(runtime.npcId or "-")
        .. " mode=" .. tostring(runtime.mode or "-")
        .. " node=" .. tostring(runtime.node or "-")
        .. " state=" .. tostring(runtime.requestedState or "-")
        .. "/" .. tostring(runtime.actionState or "-")
        .. "/" .. tostring(runtime.advancedState or "-")
        .. " clip=" .. tostring(runtime.requestedClip or "-")
        .. " track=" .. tostring(runtime.track or "-")
        .. " bump=" .. tostring(runtime.bumpType or "-")
        .. " useless=" .. tostring(runtime.useless))
    if active
        and PNC.AnimationTrace
        and PNC.AnimationTrace.DumpBody
    then
        PNC.AnimationTrace.DumpBody(active.body)
    end
    return runtime
end
