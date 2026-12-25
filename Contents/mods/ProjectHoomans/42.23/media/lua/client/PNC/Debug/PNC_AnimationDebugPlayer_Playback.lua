-- PNC_AnimationDebugPlayer_Playback.lua
-- Playback start, stop, replay, and finish lifecycle for AnimationDebugPlayer.

local Player = PNC.AnimationDebugPlayer
local Internal = Player.Internal
local Equipment = Internal.Equipment
local Track = Internal.Track
local Conditions = Internal.Conditions
local Animation = Internal.Animation
local nowMillis = Internal.nowMillis
local bodyID = Internal.bodyID
local findBumpType = Internal.findBumpType
local isPipelineMode = Internal.isPipelineMode

function Player.Stop(reason)
    local active = Player.active
    if not active then return false end
    local effects = PNC.ClientFirearmEffects
    local anchor = PNC.NameplateFirearmAnchor
    if effects
        and effects.IsSimulationActive
        and effects.IsSimulationActive(active.body, active.npcId)
        and effects.StopSimulation
    then
        effects.StopSimulation()
    end
    if anchor and anchor.IsTarget
        and anchor.IsTarget(active.body, active.npcId)
        and anchor.ClearTarget
    then
        anchor.ClearTarget()
    end
    if isPipelineMode(active.mode)
        and Animation
        and Animation.FinishBump
    then
        Animation.FinishBump(active.body, true)
    end
    Track.release(active)
    Equipment.restore(active)
    Conditions.restore(active)
    Conditions.clear(active)
    if active.body
        and active.body.setUseless
        and active.uselessBefore ~= nil
    then
        active.body:setUseless(active.uselessBefore)
    end
    -- The ranged switch is session-scoped. Closing/replacing the preview must
    -- never carry a temporary equipment preference into a later animation.
    Player.forceRanged = false
    Player.lastResult = {
        ok = true,
        reason = tostring(reason or "stopped"),
        at = nowMillis(),
        mode = active.mode,
        node = active.entry and active.entry.node or nil,
    }
    Player.active = nil
    return true
end

local function begin(
    entry,
    npcId,
    body,
    mode,
    record,
    applySelectors,
    options
)
    -- Keep the temporary ranged preference while replacing/replaying a clip.
    -- Player.Stop still clears it for an explicit stop or a failed start.
    local preserveRanged = Player.forceRanged == true
    Player.Stop("replaced")
    Player.forceRanged = preserveRanged
    body = Player.ResolveBody(npcId, body)
    if not body then
        Player.lastResult = {
            ok = false,
            reason = "selected NPC has no local live body",
            at = nowMillis(),
        }
        return nil, "no_local_body"
    end
    if not entry then
        Player.lastResult = {
            ok = false,
            reason = "no animation node selected",
            at = nowMillis(),
        }
        return nil, "no_entry"
    end
    local active = {
        body = body,
        npcId = tostring(npcId or bodyID(body)),
        entry = entry,
        mode = mode,
        record = record or {
            id = tostring(npcId or bodyID(body)),
            runtime = { debug = true },
        },
        startedAt = nowMillis(),
        previousVariables = {},
        skippedSelectors = {},
        bumpOptions = options,
        holdPose = Player.holdPose == true,
        poseHeld = false,
        previousEquipmentVariables = {},
        uselessBefore = body.isUseless
            and body:isUseless() == true
            or false,
    }
    Player.active = active
    if applySelectors ~= false then
        Conditions.save(active)
    end
    if Player.forceRanged then
        local rangedOK, rangedReason = Equipment.applyRanged(active)
        if not rangedOK then
            active.equipmentFailure = rangedReason
        end
    end
    Conditions.mark(active)
    return active
end

local function completeStart(active, ok, reason)
    local result = {
        ok = ok == true,
        reason = tostring(reason or (ok and "playing" or "failed")),
        at = nowMillis(),
        mode = active and active.mode or nil,
        node = active and active.entry and active.entry.node or nil,
    }
    if ok ~= true then
        Player.Stop(reason or "play_failed")
    end
    Player.lastResult = result
    print("[PNC][ANIMPLAYER] start"
        .. " ok=" .. tostring(result.ok)
        .. " npc=" .. tostring(active and active.npcId or "-")
        .. " mode=" .. tostring(result.mode or "-")
        .. " state=" .. tostring(
            active and active.entry and active.entry.state or "-"
        )
        .. " node=" .. tostring(result.node or "-")
        .. " clip=" .. tostring(
            active and active.entry and active.entry.anim or "-"
        )
        .. " reason=" .. tostring(result.reason)
        .. " skipped=" .. table.concat(
            active and active.skippedSelectors or {},
            ","
        ))
    return ok == true, reason
end

function Player.PlayXML(entry, npcId, body, record, options)
    local active, reason = begin(
        entry,
        npcId,
        body,
        "xml",
        record,
        true,
        options
    )
    if not active then return false, reason end
    local bumpType = findBumpType(entry)
    if bumpType and Animation and Animation.PlayBump then
        active.mode = "xml_pipeline"
        Conditions.mark(active)
        local ok, playReason = Animation.PlayBump(
            body,
            active.record,
            bumpType,
            options
        )
        return completeStart(
            active,
            ok,
            ok and "xml_pipeline_started"
                or playReason
        )
    end
    if not entry.playable or not entry.anim or entry.anim == "" then
        return completeStart(active, false, "node_has_no_clip")
    end
    if body.setUseless then body:setUseless(false) end
    local nativeOK, nativeReason = Track.nativePlay(active)
    if not nativeOK then
        if body.PlayAnimUnlooped then
            body:PlayAnimUnlooped(tostring(entry.anim))
            active.trackSource = "body.PlayAnimUnlooped"
        elseif body.PlayAnim then
            body:PlayAnim(tostring(entry.anim))
            active.trackSource = "body.PlayAnim"
        else
            return completeStart(active, false, nativeReason)
        end
    end
    if PNC.AnimationTrace and PNC.AnimationTrace.Sample then
        PNC.AnimationTrace.Sample(body, "debug_xml_play", nil, true)
    end
    return completeStart(active, true, "xml_selectors_clip_started")
end

function Player.PlayPipeline(entry, npcId, body, record, options)
    local bumpType = findBumpType(entry)
    if not bumpType then return false, "node_has_no_bump_type" end
    local active, reason = begin(
        entry,
        npcId,
        body,
        "pipeline",
        record,
        true,
        options
    )
    if not active then return false, reason end
    if not Animation or not Animation.PlayBump then
        return completeStart(active, false, "pnc_pipeline_unavailable")
    end
    local ok, playReason = Animation.PlayBump(
        body,
        active.record,
        bumpType,
        options
    )
    return completeStart(active, ok, playReason)
end

function Player.PlayRaw(entry, npcId, body, record)
    local active, reason = begin(
        entry,
        npcId,
        body,
        "raw",
        record,
        false
    )
    if not active then return false, reason end
    if not entry.playable or not entry.anim or entry.anim == "" then
        return completeStart(active, false, "node_has_no_clip")
    end
    if body.setUseless then body:setUseless(false) end
    local nativeOK, nativeReason = Track.nativePlay(active)
    if not nativeOK then
        if body.PlayAnimUnlooped then
            body:PlayAnimUnlooped(tostring(entry.anim))
            active.trackSource = "body.PlayAnimUnlooped"
        elseif body.PlayAnim then
            body:PlayAnim(tostring(entry.anim))
            active.trackSource = "body.PlayAnim"
        else
            return completeStart(active, false, nativeReason)
        end
    end
    if PNC.AnimationTrace and PNC.AnimationTrace.Sample then
        PNC.AnimationTrace.Sample(body, "debug_raw_play", nil, true)
    end
    return completeStart(active, true, "raw_clip_started")
end

function Player.Replay()
    local active = Player.active
    if not active then return false, "nothing_to_replay" end
    local entry = active.entry
    local npcId = active.npcId
    local body = active.body
    local record = active.record
    if isPipelineMode(active.mode) then
        return Player.PlayPipeline(
            entry,
            npcId,
            body,
            record,
            active.bumpOptions
        )
    end
    if active.mode == "raw" then
        return Player.PlayRaw(entry, npcId, body, record)
    end
    return Player.PlayXML(
        entry,
        npcId,
        body,
        record,
        active.bumpOptions
    )
end

function Player.Finish()
    local active = Player.active
    if not active then return false, "nothing_playing" end
    if isPipelineMode(active.mode)
        and Animation
        and Animation.FinishBump
    then
        Animation.FinishBump(active.body, true)
        Player.lastResult = {
            ok = true,
            reason = "finish_signalled",
            at = nowMillis(),
            mode = active.mode,
            node = active.entry.node,
        }
        return true, "finish_signalled"
    end
    if active.body.reportEvent then
        active.body:reportEvent("ActiveAnimFinishing")
        Player.lastResult = {
            ok = true,
            reason = "active_anim_finishing_reported",
            at = nowMillis(),
            mode = active.mode,
            node = active.entry.node,
        }
        return true, "active_anim_finishing_reported"
    end
    return false, "finish_event_unavailable"
end
