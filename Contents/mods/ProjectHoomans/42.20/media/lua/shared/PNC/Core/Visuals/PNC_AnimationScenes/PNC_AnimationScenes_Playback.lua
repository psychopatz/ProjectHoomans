local Scenes = PNC.AnimationScenes
local Internal = Scenes.Internal
local Core = PNC.Core

local PERSISTENT_LEASE_MS = 10000
local MIN_STEP_GAP_MS = 100

local function notifyStart(definition, record, zombie, scene, step, now)
    local ok
    local result
    if type(definition.onStart) ~= "function" then
        return true
    end
    ok, result = pcall(
        definition.onStart,
        record,
        zombie,
        scene,
        step,
        now
    )
    if not ok then
        if Core and Core.LogWarn then
            Core.LogWarn(
                "PNC animation scene start callback failed: "
                    .. tostring(result)
            )
        end
        return false, "scene_start_callback_failed"
    end
    if result == false then
        return false, "scene_start_callback_rejected"
    end
    return true
end

function Internal.MarkSceneSync(record, eventName)
    if not record then return end
    record.runtime = record.runtime or {}
    record.runtime.forceSyncEvent = eventName or "animation_scene"
end

function Internal.SceneLeaseUntil(scene, now)
    if scene.loop == true and (tonumber(scene.finishAt) or 0) <= 0 then
        return now + PERSISTENT_LEASE_MS
    end
    return tonumber(scene.finishAt) or (now + PERSISTENT_LEASE_MS)
end

function Internal.ClearLocalSceneKey(zombie)
    local modData = zombie and zombie.getModData
        and zombie:getModData() or nil
    if modData then
        modData.PNC_ClientAnimationSceneKey = nil
    end
end

function Internal.NextRandom(limit)
    limit = math.max(1, math.floor(tonumber(limit) or 1))
    if ZombRand then
        return ZombRand(limit)
    end
    return math.random(0, limit - 1)
end

function Internal.BuildStepOrder(definition, previousStepIndex)
    local order = {}
    local i
    local swapIndex
    for i = 1, #definition.steps do
        order[i] = i
    end
    if definition.sequenceMode == "shuffle" then
        for i = #order, 2, -1 do
            swapIndex = Internal.NextRandom(i) + 1
            order[i], order[swapIndex] = order[swapIndex], order[i]
        end
        if #order > 1
            and previousStepIndex ~= nil
            and order[1] == previousStepIndex
        then
            order[1], order[2] = order[2], order[1]
        end
    end
    return order
end

function Internal.StepGap(definition)
    local gap = math.max(0, tonumber(definition.stepGapMs) or 0)
    local jitter = math.max(
        0,
        tonumber(definition.stepGapJitterMs) or 0
    )
    if gap > 0 or jitter > 0 then
        gap = math.max(MIN_STEP_GAP_MS, gap)
    end
    return gap + Internal.NextRandom(jitter + 1)
end

function Internal.MarkStepKey(zombie, scene)
    local modData = zombie and zombie.getModData
        and zombie:getModData() or nil
    if modData then
        modData.PNC_ClientAnimationSceneKey =
            tostring(scene.id)
                .. ":" .. tostring(scene.revision)
                .. ":" .. tostring(scene.playbackRevision)
    end
end

function Internal.ActivateStep(record, zombie, scene, definition, now)
    local stepIndex = scene.order[scene.stepPosition]
    local step = stepIndex and definition.steps[stepIndex] or nil
    local durationMs
    if not step then return false, "scene_step_missing" end
    durationMs = step.durationMs
    if scene.durationOverride ~= nil and #definition.steps == 1 then
        durationMs = scene.durationOverride
    end
    scene.stepIndex = stepIndex
    scene.stepId = step.id
    scene.route = tostring(step.route or "bump")
    scene.bump = step.bump
    scene.loop = step.loop == true
    scene.stepStartedAt = now
    scene.finishAt = durationMs > 0 and now + durationMs or 0
    scene.nextStepAt = nil
    scene.playbackRevision =
        (tonumber(scene.playbackRevision) or 0) + 1
    local started, startReason = notifyStart(
        definition, record, zombie, scene, step, now
    )
    if not started then return false, startReason end
    local driver = PNC.AnimationDriver
    local stepRoute = tostring(step.route or "bump")
    if driver and type(driver.Start) == "function" then
        local played, playReason = driver.Start(zombie, record, {
            ownerToken = "scene:" .. tostring(definition.id),
            forceTakeover = true,
            route = stepRoute,
            bump = step.bump,
            track = step.animVars,
            sceneId = definition.id,
            sceneRevision = scene.revision,
            playbackRevision = scene.playbackRevision,
            leaseUntil = Internal.SceneLeaseUntil(scene, now),
            keepManagedUseless = definition.keepManagedUseless == true
                and true or nil,
        })
        if played == false then
            return false, playReason or "scene_bump_rejected"
        end
    elseif stepRoute == "bump" and PNC.Animation and PNC.Animation.PlayBump then
        local played
        local playReason
        played, playReason = PNC.Animation.PlayBump(
            zombie,
            record,
            step.bump,
            {
            sceneId = definition.id,
            sceneRevision = scene.revision,
            playbackRevision = scene.playbackRevision,
            leaseUntil = Internal.SceneLeaseUntil(scene, now),
            keepManagedUseless = definition.keepManagedUseless == true
                and true or nil,
            }
        )
        if played == false then
            return false, playReason or "scene_bump_rejected"
        end
    end
    Internal.MarkStepKey(zombie, scene)
    Internal.MarkSceneSync(record, "animation_scene_step")
    return true, step
end

local function advanceSequence(scene, definition, completedStepIndex)
    scene.stepPosition = (tonumber(scene.stepPosition) or 1) + 1
    if scene.stepPosition <= #scene.order then
        return true
    end
    if scene.repeatMode ~= "loop" then
        return false
    end
    scene.order = Internal.BuildStepOrder(definition, completedStepIndex)
    scene.stepPosition = 1
    scene.sequenceIteration =
        (tonumber(scene.sequenceIteration) or 1) + 1
    return true
end

function Internal.ScheduleNextStep(
    record,
    zombie,
    scene,
    definition,
    now
)
    local completedStepIndex = scene.stepIndex
    if definition.retainBump == true then
        if not advanceSequence(scene, definition, completedStepIndex) then
            if scene.bump
                and PNC.Animation
                and PNC.Animation.FinishBump
            then
                PNC.Animation.FinishBump(zombie, true)
            end
            scene.bump = nil
            scene.loop = false
            scene.finishAt = 0
            Internal.ClearLocalSceneKey(zombie)
            Internal.ClearScene(record, zombie, "completed", false)
            return false
        end
        -- Keep the existing BumpedState lease while selecting the next
        -- compatible sitting clip. This removes the nil-bump/inter-step gap
        -- that made ground sitting visibly stand up between variants.
        local started, reason = Internal.ActivateStep(
            record,
            zombie,
            scene,
            definition,
            now
        )
        if not started then
            Internal.ClearScene(
                record,
                zombie,
                reason or "step_start_failed",
                true
            )
            return false
        end
        return true
    end
    if scene.route == "anim_vars" and zombie
        and PNC.AnimationDriver and type(PNC.AnimationDriver.Stop) == "function"
    then
        PNC.AnimationDriver.Stop(zombie, record, "scene:" .. tostring(definition.id), {
            route = "anim_vars",
        })
    elseif scene.bump and PNC.Animation and PNC.Animation.FinishBump then
        PNC.Animation.FinishBump(zombie, true)
    end
    scene.bump = nil
    scene.route = nil
    scene.loop = false
    scene.finishAt = 0
    Internal.ClearLocalSceneKey(zombie)
    if not advanceSequence(scene, definition, completedStepIndex) then
        Internal.ClearScene(record, zombie, "completed", false)
        return false
    end
    scene.nextStepAt = now + Internal.StepGap(definition)
    Internal.MarkSceneSync(record, "animation_scene_step_gap")
    return true
end
