PNC = PNC or {}
PNC.WorkAnimation = PNC.WorkAnimation or {}
PNC.TaskAnimation = PNC.WorkAnimation

local WorkAnimation = PNC.WorkAnimation
local Scenes = PNC.AnimationScenes

WorkAnimation.WORK_CATEGORIES = {
    production = true,
    lumber = true,
    fishing = true,
    scavenge = true,
    medical = true,
}

local WORK_PREFIXES = {
    "production.",
    "work.",
    "lumber.",
    "fishing.",
    "scavenge.",
    "medical.",
}

---Returns true when `scene` is a work-owned animation scene across any colony
---work domain (production/construction/craft/research/corpse, lumber, fishing,
---or farming tile work).
function WorkAnimation.IsWorkScene(scene)
    if type(scene) ~= "table" then return false end
    local id = tostring(scene.id or "")
    if id == "" then return false end
    if id == "facility.farm.work" then return true end
    for i = 1, #WORK_PREFIXES do
        local prefix = WORK_PREFIXES[i]
        if string.sub(id, 1, #prefix) == prefix then
            return true
        end
    end
    local scenes = PNC.AnimationScenes
    local def = scenes and type(scenes.Get) == "function"
        and scenes.Get(id) or nil
    return def ~= nil
        and WorkAnimation.WORK_CATEGORIES[tostring(def.category or "")] == true
end

---Clears all task/work-owned AnimSet variables on a live body.
function WorkAnimation.ClearVariables(zombie, opts)
    if not zombie or type(zombie.setVariable) ~= "function" then return end
    zombie:setVariable("PNCWorkOperation", "")
    zombie:setVariable("PNCLumbering", false)
    if not (type(opts) == "table" and opts.preserveCorpseCarry == true) then
        zombie:setVariable("PNCCorpseCarrying", false)
        if PNC.AnimationDriver and type(PNC.AnimationDriver.Stop) == "function" then
            PNC.AnimationDriver.Stop(zombie, nil, "corpse_haul_drag", {
                route = "anim_vars",
            })
        end
    end
    zombie:setVariable("PNCZombieBitingNPC", false)
    zombie:setVariable("LootPosition", "")
end

---Single authoritative task/work-animation teardown for completion, cancel,
---abort, lease end, and stale-state recovery across Work, Medical, and Scavenge.
function WorkAnimation.StopForWorker(record, zombie, reason, opts)
    if type(record) ~= "table" then return false end
    opts = type(opts) == "table" and opts or {}
    local runtime = record.runtime
    if not zombie and PNC.Registry and type(PNC.Registry.GetLiveZombie) == "function" then
        zombie = PNC.Registry.GetLiveZombie(record.id)
    end
    local stopped = false
    if runtime and WorkAnimation.IsWorkScene(runtime.animationScene)
        and (opts.force == true or not runtime.animationSceneDebug)
    then
        if PNC.AnimationScenes and type(PNC.AnimationScenes.Stop) == "function" then
            stopped = PNC.AnimationScenes.Stop(record, zombie,
                reason or "work_stopped") == true
        else
            runtime.animationScene = nil
            stopped = true
        end
    end
    if runtime and opts.preserveActionProps ~= true then
        runtime.sceneActionProps = nil
    end
    if opts.preserveSequence ~= true and PNC.WorkSequence
        and type(PNC.WorkSequence.Reset) == "function"
    then
        PNC.WorkSequence.Reset(record)
    end
    WorkAnimation.ClearVariables(zombie, opts)
    return stopped
end

---Shared one-shot work animation state machine used by Farming, Lumber,
---Fishing, WorkOutputService, and WorkSequence without duplicated boilerplate.
function WorkAnimation.RunOneShot(context, record, body, sceneId, reason, opts)
    opts = type(opts) == "table" and opts or {}
    local slot = tostring(opts.slot or "_animRequested")
    local runtime = record and record.runtime or nil
    local requested = context and context[slot] == sceneId
    local scene = runtime and runtime.animationScene or nil
    if scene and tostring(scene.id or "") == tostring(sceneId) then
        if context then context[slot] = sceneId end
        return "running", scene
    end
    local last = runtime and runtime.lastAnimationScene or nil
    local revMatches = opts.sceneRevision == nil
        or (last and tonumber(last.revision) == tonumber(opts.sceneRevision))
    if requested and last and tostring(last.id or "") == tostring(sceneId)
        and revMatches
        and tostring(last.reason or "") == "completed"
    then
        context[slot] = nil
        return "completed", last
    end
    if not body and opts.requireLiveBody == true then
        return "failed", "LIVE_BODY_REQUIRED"
    end
    if not PNC.AnimationScenes or type(PNC.AnimationScenes.Request) ~= "function" then
        if opts.completeIfUnavailable == true then
            return "completed"
        end
        return "failed", "WORK_ANIMATION_UNAVAILABLE"
    end
    local reqOpts = {
        reason = reason,
        repeatMode = "once",
        ownerLeaseId = opts.ownerLeaseId or (runtime and runtime.taskLeaseId),
    }
    if opts.durationMs ~= nil then
        reqOpts.durationMs = tonumber(opts.durationMs)
    end
    if opts.now ~= nil then
        reqOpts.now = opts.now
    end
    local started, result = PNC.AnimationScenes.Request(record, body, sceneId, reqOpts)
    if started == false then
        return "failed", tostring(result or "WORK_ANIMATION_FAILED")
    end
    if context then context[slot] = sceneId end
    return "started", result
end

---Shared helper to register standardized one-shot work pickup/deposit aliases
---without duplicating scene definitions across chore modules.
function WorkAnimation.RegisterTransferAlias(sceneId, label, description, category)
    local scenes = PNC.AnimationScenes
    if not scenes or type(scenes.Register) ~= "function" then return false end
    return scenes.Register(sceneId, {
        label = label,
        description = description,
        category = tostring(category or "production"),
        priority = 45,
        repeatMode = "once",
        blocking = false,
        bump = "Loot",
        durationMs = 900,
        interrupts = {
            movement = true,
            combat = true,
            externalBump = true,
            abstract = true,
        },
    })
end

local function isProductionLoopStillValid(record, _zombie, scene)
    if type(record) ~= "table" or type(scene) ~= "table" then return true end
    local runtime = record.runtime
    if runtime and runtime.animationSceneDebug then return true end
    -- Only enforce order liveness when started by WorkBehavior ("production_*").
    -- Standalone/debug scene requests without a production_ reason stay valid.
    local reason = tostring(scene.reason or "")
    if string.sub(reason, 1, 11) ~= "production_" then return true end
    local spec = record.orderSpec
    if type(spec) ~= "table" or tostring(spec.kind or "") ~= "production_work" then
        return false
    end
    local queries = PNC.WorkService and PNC.WorkService.Queries
    if queries and type(queries.Get) == "function" and spec.workOrderId then
        local durable = queries.Get(spec.workOrderId)
        if type(durable) ~= "table" then return false end
        local st = tostring(durable.status or "")
        if st == "COMPLETED" or st == "CANCELLED" or st == "FAILED"
            or st == "WORLD_EFFECT_PENDING"
        then
            return false
        end
        if durable.workerId ~= nil
            and tostring(durable.workerId) ~= tostring(record.id or "")
        then
            return false
        end
    end
    return true
end

local function onProductionLoopStop(_record, zombie)
    if zombie and type(zombie.setVariable) == "function" then
        zombie:setVariable("PNCWorkOperation", "")
    end
end

if not Scenes or not Scenes.Register then return WorkAnimation end
local function tr(key) return PNC.Translation and PNC.Translation.GetKey and PNC.Translation.GetKey(key) or tostring(key) end
local RESEARCH_LABEL = tr("UI_PNC_WorkScene_Research")
local CRAFT_LABEL = tr("UI_PNC_WorkScene_Craft")
local DISASSEMBLY_LABEL = tr("UI_PNC_WorkScene_Disassemble")
local CONSTRUCTION_LABEL = tr("UI_PNC_WorkScene_Construct")
local CORPSE_GRAB_LABEL = tr("UI_PNC_WorkScene_CorpseGrab")
local CORPSE_DROP_LABEL = tr("UI_PNC_WorkScene_CorpseDrop")

local function interrupts()
    return { movement = true, combat = true, externalBump = true,
        abstract = true }
end

local function startCorpseGrab(_, zombie)
    if zombie and zombie.setVariable then
        zombie:setVariable("PNCZombieBitingNPC", true)
    end
    return true
end

local function stopCorpseGrab(_, zombie)
    if zombie and zombie.setVariable then
        zombie:setVariable("PNCZombieBitingNPC", false)
    end
end

Scenes.Register("production.research", {
    label = RESEARCH_LABEL,
    description = tr("UI_PNC_WorkScene_ResearchDescription"),
    category = "production", priority = 40, repeatMode = "loop",
    -- WorkBehavior must keep ticking while the scene supplies presentation;
    -- otherwise a blocking loop owns BehaviorSystem and freezes work progress.
    blocking = false, stepGapMs = 180,
    steps = {
        { id = "read_book", bump = "ReadBook", durationMs = 5200 },
        { id = "wipe_brow", bump = "WipeBrow", durationMs = 1800 },
        { id = "read_book_again", bump = "ReadBook", durationMs = 5200 },
        { id = "wipe_head", bump = "WipeHead", durationMs = 1900 },
        { id = "affirm", bump = "Yes", durationMs = 1700 },
    },
    interrupts = interrupts(),
    onTick = isProductionLoopStillValid,
    onStop = onProductionLoopStop,
})

Scenes.Register("production.craft", {
    label = CRAFT_LABEL,
    description = tr("UI_PNC_WorkScene_CraftDescription"),
    category = "production", priority = 40, repeatMode = "loop",
    blocking = false, stepGapMs = 250,
    steps = {
        { id = "measure", bump = "Build", durationMs = 3200 },
        { id = "assemble", bump = "SawLog", durationMs = 4200 },
    },
    interrupts = interrupts(),
    onTick = isProductionLoopStillValid,
    onStop = onProductionLoopStop,
})

Scenes.Register("production.disassemble", {
    label = DISASSEMBLY_LABEL,
    description = tr("UI_PNC_WorkScene_DisassembleDescription"),
    category = "production", priority = 40, repeatMode = "loop",
    blocking = false, bump = "Build", durationMs = 3800,
    interrupts = interrupts(),
    onTick = isProductionLoopStillValid,
    onStop = onProductionLoopStop,
})

Scenes.Register("production.construct", {
    label = CONSTRUCTION_LABEL,
    description = tr("UI_PNC_WorkScene_ConstructDescription"),
    category = "production", priority = 40, repeatMode = "loop",
    -- These are the two concrete PNC bump nodes exposed by the animation
    -- graph. The scene remains nonblocking so WorkBehavior can keep adding
    -- work points while the ordered sequence repeats for the whole task.
    blocking = false, stepGapMs = 150,
    steps = {
        { id = "hammer_high", bump = "Hammer", durationMs = 2800 },
        { id = "hammer_low", bump = "HammerLow", durationMs = 3000 },
    },
    interrupts = interrupts(),
    onTick = isProductionLoopStillValid,
    onStop = onProductionLoopStop,
})

Scenes.Register("work.grab", {
    label = CORPSE_GRAB_LABEL,
    description = tr("UI_PNC_WorkScene_CorpseGrabDescription"),
    category = "production", priority = 45, repeatMode = "once",
    blocking = false, bump = "Loot", durationMs = 900,
    interrupts = interrupts(),
})

Scenes.Register("work.deposit", {
    label = CORPSE_DROP_LABEL,
    description = tr("UI_PNC_WorkScene_CorpseDropDescription"),
    category = "production", priority = 45, repeatMode = "once",
    blocking = false, bump = "Loot", durationMs = 900,
    interrupts = interrupts(),
})

Scenes.Register("production.corpse_grab", {
    label = CORPSE_GRAB_LABEL,
    description = tr("UI_PNC_WorkScene_CorpseGrabDescription"),
    category = "production", priority = 50, repeatMode = "once",
    blocking = false, route = "anim_vars",
    animVars = {
        style = "carry_drag",
        role = "Carrier",
        phase = "lift",
        clip = "PNC_CarryDragLift",
    },
    durationMs = 1100,
    interrupts = interrupts(),
})

Scenes.Register("production.corpse_drop", {
    label = CORPSE_DROP_LABEL,
    description = tr("UI_PNC_WorkScene_CorpseDropDescription"),
    category = "production", priority = 50, repeatMode = "once",
    blocking = false, route = "anim_vars",
    animVars = {
        style = "carry_drag",
        role = "Carrier",
        phase = "lower",
        clip = "PNC_CarryDragLower",
    },
    durationMs = 900,
    interrupts = interrupts(),
})

if PNC.WorkSequence and PNC.WorkSequence.Register then
    PNC.WorkSequence.Register("CORPSE_HAUL", {
        actions = {
            GRAB_PENDING = {
                sceneId = "production.corpse_grab",
                durationMs = 1100,
                reason = "corpse_haul_grab",
            },
            DROP_PENDING = {
                sceneId = "production.corpse_drop",
                durationMs = 900,
                reason = "corpse_haul_drop",
            },
        },
    })
end

return true
