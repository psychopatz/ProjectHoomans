-- Static Scene-ID Integrity Smoke + Lease-Bound Animation Ownership + WorkDefinitions Scene Metadata.
-- 1. Loads every AnimationScene definition file and scans all Lua files under
--    Contents/mods/ProjectHoomans/42.23/media/lua/ to ensure every literal sceneId
--    passed to AnimationScenes.Request / grabSceneId / depositSceneId / SCENE_BY_OPERATION
--    is actually registered in PNC.AnimationScenes.
-- 2. Verifies ownerLeaseId auto-stops a looping scene the instant its Tasking lease ends.
-- 3. Verifies WorkDefinitions.SceneForOperation / GrabSceneForOperation / DepositSceneForOperation.

local T = require "tests/support/test"
T.addPackagePaths()
T.addPackagePaths({ { "ProjectHoomans", "common_lua" }, { "ProjectHoomans", "shared" } })

local now = 5000
local activeLeases = {}
local finishBumps = 0

ZombRand = function() return 0 end

PNC = {
    Const = {
        PRESENCE_LIVE = "live",
        ANIMATION_IDLE_SCENE_MIN_MS = 8000,
        ANIMATION_IDLE_SCENE_JITTER_MS = 12000,
    },
    Core = {
        Now = function() return now end,
        LogWarn = function() end,
    },
    Translation = {
        GetKey = function(k) return tostring(k) end,
    },
    Animation = {
        PlayBump = function() return true end,
        MaintainBump = function() return true end,
        FinishBump = function() finishBumps = finishBumps + 1 end,
        Apply = function() end,
    },
    LiveBodyControl = {
        IsTraversalBumpType = function() return false end,
    },
    TaskLeaseService = {
        Get = function(id) return activeLeases[tostring(id or "")] end,
    },
    BehaviorCommon = {
        ClearCombatTarget = function() end,
        HaltMovement = function() end,
    },
}

T.load("ProjectHoomans", "shared", "PNC/Core/Visuals/PNC_AnimationScenes.lua")
T.load("ProjectHoomans", "shared", "PNC/Core/Visuals/PNC_AnimationSceneDefinitions.lua")
T.load("ProjectHoomans", "shared", "PNC/Core/Production/PNC_WorkSequence.lua")
T.load("ProjectHoomans", "shared", "PNC/Core/Production/PNC_WorkAnimationScenes.lua")
T.load("ProjectHoomans", "shared", "PNC/Core/Lumber/PNC_LumberAnimationScenes.lua")
T.load("ProjectHoomans", "shared", "PNC/Core/Fishing/PNC_FishingAnimationScenes.lua")
T.load("ProjectHoomans", "shared", "PNC/Core/Scavenge/PNC_ScavengeAnimationScenes.lua")
T.load("ProjectHoomans", "shared", "PNC/Core/Production/WorkDefinition/PNC_WorkDefinitions.lua")

-- Verify Colony.lua workDefs scene metadata flows into WorkDefinitions
local colonyData = T.load("ProjectHoomans", "common_lua", "PNC/WorkScenario/Defs/Colony.lua")
T.truthy(type(colonyData) == "table" and type(colonyData.workDefs) == "table",
    "WorkScenario/Defs/Colony.lua loads workDefs")
PNC.WorkDefinitions.RegisterWorkDefs(colonyData.workDefs)
T.equal(PNC.WorkDefinitions.SceneForOperation("LUMBER"), "lumber.chop",
    "LUMBER workSceneId driven by Colony workDefs")
T.equal(PNC.WorkDefinitions.GrabSceneForOperation("LUMBER"), "work.grab",
    "LUMBER grabSceneId unified onto work.grab via Colony workDefs")
T.equal(PNC.WorkDefinitions.DepositSceneForOperation("LUMBER"), "work.deposit",
    "LUMBER depositSceneId unified onto work.deposit via Colony workDefs")
T.equal(PNC.WorkDefinitions.SceneForOperation("FISHING"), "fishing.cast",
    "FISHING workSceneId driven by Colony workDefs")
T.equal(PNC.WorkDefinitions.StrikeSceneForOperation("FISHING"), "fishing.strike",
    "FISHING strikeSceneId driven by Colony workDefs")
T.equal(PNC.WorkDefinitions.SceneForOperation("FARMING"), "facility.farm.work",
    "FARMING workSceneId driven by Colony workDefs")
T.truthy(PNC.AnimationScenes.Get("lumber.grab") ~= nil
    and PNC.AnimationScenes.Get("lumber.deposit") ~= nil,
    "backward-compatible lumber.grab / lumber.deposit aliases remain registered")

-- ---------------------------------------------------------------------------
-- 1. Verify WorkDefinitions scene metadata resolves to registered scenes
-- ---------------------------------------------------------------------------
local workOps = {
    "RESEARCH", "CRAFT", "DISASSEMBLE", "CONSTRUCT", "RECONSTRUCT",
    "DECONSTRUCT", "BUILD_OBJECT", "LUMBER", "FISHING", "FARMING", "CORPSE_HAUL",
}
for _, op in ipairs(workOps) do
    local ws = PNC.WorkDefinitions.SceneForOperation(op)
    if ws then
        T.truthy(PNC.AnimationScenes.Get(ws) ~= nil,
            "WorkDefinitions.SceneForOperation(" .. op .. ")='" .. ws .. "' must be registered")
    end
    local gs = PNC.WorkDefinitions.GrabSceneForOperation(op)
    T.truthy(PNC.AnimationScenes.Get(gs) ~= nil,
        "WorkDefinitions.GrabSceneForOperation(" .. op .. ")='" .. gs .. "' must be registered")
    local ds = PNC.WorkDefinitions.DepositSceneForOperation(op)
    T.truthy(PNC.AnimationScenes.Get(ds) ~= nil,
        "WorkDefinitions.DepositSceneForOperation(" .. op .. ")='" .. ds .. "' must be registered")
end

-- ---------------------------------------------------------------------------
-- 2. Static scan of all mod Lua files: every referenced literal scene ID must be registered
-- ---------------------------------------------------------------------------
local modRoot = T.path("ProjectHoomans", "shared", ""):gsub("/42%.23/media/lua/shared/?$", "")
local pipe = assert(io.popen(
    'grep -rlE "(AnimationScenes\\.Request|[Ss]cene[Ii][Dd]|OneShot|oneShotFarmAnimation|ACTION_SCENE)" "'
        .. modRoot .. '/42.23/media/lua" "' .. modRoot .. '/common/media/lua" --include="*.lua" | sort',
    "r"
))
local missing = {}
local checkedCount = 0
local knownPrefixes = {
    ["production."] = true,
    ["work."] = true,
    ["lumber."] = true,
    ["fishing."] = true,
    ["scavenge."] = true,
    ["facility."] = true,
    ["ambient."] = true,
    ["survival."] = true,
    ["social."] = true,
    ["idle."] = true,
    ["suicide."] = true,
}
-- Direct Animation.PlayBump diagnostic labels (not AnimationScenes.Request IDs).
local directBumpDiagnosticTags = {
    ["facility.sleep.wake"] = true,
}

local function checkLiteral(filePath, sceneId)
    if type(sceneId) ~= "string" or sceneId == "" then return end
    if sceneId:sub(-1) == "." then return end -- prefix concatenation like "facility.sleep." .. variant
    if directBumpDiagnosticTags[sceneId] then return end
    local dot = sceneId:find(".", 1, true)
    if not dot then return end
    local prefix = sceneId:sub(1, dot)
    if not knownPrefixes[prefix] then return end
    checkedCount = checkedCount + 1
    if not PNC.AnimationScenes.Get(sceneId) then
        missing[#missing + 1] = filePath .. " -> '" .. sceneId .. "'"
    end
end

for filePath in pipe:lines() do
    local fh = io.open(filePath, "r")
    if fh then
        local src = fh:read("*a")
        fh:close()
        -- Check AnimationScenes.Request(record, body, "scene.id", ...)
        for sid in src:gmatch('AnimationScenes%.Request%s*%([^,]+,[^,]+,%s*["\']([%w_%.-]+)["\']') do
            checkLiteral(filePath, sid)
        end
        -- Check sceneId / grabSceneId / depositSceneId / workSceneId / strikeSceneId assignments (including ["key"] = "val")
        for sid in src:gmatch('[%w_]*[Ss]cene[Ii][Dd]["\']?%]?%s*=%s*["\']([%w_%.-]+)["\']') do
            checkLiteral(filePath, sid)
        end
        -- Check ACTION_SCENE style { id = "scavenge.rip", ... }
        for sid in src:gmatch('id%s*=%s*["\']([%w_%.-]+)["\']') do
            checkLiteral(filePath, sid)
        end
        -- Check oneShotFarmAnimation / OneShotAnimation / RunOneShot literal scene IDs
        for sid in src:gmatch('OneShot[%w_]*%s*%([^,]+,[^,]+,[^,]+,%s*["\']([%w_%.-]+)["\']') do
            checkLiteral(filePath, sid)
        end
        for sid in src:gmatch('oneShotFarmAnimation%s*%([^,]+,[^,]+,[^,]+,%s*["\']([%w_%.-]+)["\']') do
            checkLiteral(filePath, sid)
        end
    end
end
pipe:close()

T.truthy(checkedCount >= 10, "static scan verified >= 10 literal scene references (" .. checkedCount .. ")")
T.equal(#missing, 0,
    "all literal animation scene IDs in mod Lua must be registered; missing: "
        .. table.concat(missing, ", "))

-- ---------------------------------------------------------------------------
-- 3. Lease-bound animation ownership (ownerLeaseId auto-stops when lease ends)
-- ---------------------------------------------------------------------------
local body = { getModData = function() return {} end }
local record = {
    id = "npc-lease-anim",
    alive = true,
    presenceState = "live",
    health = { state = "normal" },
    runtime = { taskLeaseId = "lease:work:42" },
}
activeLeases["lease:work:42"] = { leaseId = "lease:work:42", npcId = record.id }

local started, scene = PNC.AnimationScenes.Request(record, body, "production.construct", {
    now = now,
    ownerLeaseId = "lease:work:42",
})
T.truthy(started and scene ~= nil, "lease-bound scene started")
T.equal(scene.ownerLeaseId, "lease:work:42", "scene stores ownerLeaseId")

-- While lease is active, scene keeps running
T.truthy(PNC.AnimationScenes.Tick(record, body, now + 100) ~= nil,
    "lease-bound scene continues while lease exists")
T.truthy(record.runtime.animationScene ~= nil, "scene still active while lease held")

-- The instant the Tasking lease ends, AnimationScenes.Tick auto-stops the scene!
activeLeases["lease:work:42"] = nil
local bumpsBefore = finishBumps
PNC.AnimationScenes.Tick(record, body, now + 200)
T.equal(record.runtime.animationScene, nil,
    "lease-bound scene auto-stops when TaskLeaseService lease ends")
T.equal(record.runtime.lastAnimationScene.reason, "owner_lease_ended",
    "stop reason recorded as owner_lease_ended")
T.equal(finishBumps, bumpsBefore + 1, "FinishBump called on owner lease expiry")

-- ---------------------------------------------------------------------------
-- 4. WorkSequence delegates through WorkAnimation.RunOneShot with ownerLeaseId
-- ---------------------------------------------------------------------------
local seqRec = {
    id = "npc-seq-1",
    alive = true,
    presenceState = "live",
    health = { state = "normal" },
    runtime = { taskLeaseId = "lease:corpse:9" },
}
activeLeases["lease:corpse:9"] = { leaseId = "lease:corpse:9", npcId = seqRec.id }
local seqOrder = { operation = "CORPSE_HAUL", phase = "GRAB_PENDING", x = 10, y = 10, z = 0 }
PNC.WorkSequence.Tick(seqRec, body, seqOrder)
T.equal(PNC.WorkSequence.Status(seqRec, seqOrder), "running",
    "WorkSequence enters running via WorkAnimation.RunOneShot")
T.equal(seqRec.runtime.animationScene.id, "production.corpse_grab",
    "WorkSequence starts registered production.corpse_grab scene")
T.equal(seqRec.runtime.animationScene.ownerLeaseId, "lease:corpse:9",
    "WorkSequence forwards ownerLeaseId via WorkAnimation.RunOneShot")
-- Finish scene and re-tick -> completed!
local rev = seqRec.runtime.animationScene.revision
seqRec.runtime.animationScene = nil
seqRec.runtime.lastAnimationScene = {
    id = "production.corpse_grab", revision = rev, reason = "completed",
}
PNC.WorkSequence.Tick(seqRec, body, seqOrder)
T.equal(PNC.WorkSequence.Status(seqRec, seqOrder), "completed",
    "WorkSequence completes cleanly via WorkAnimation.RunOneShot")

T.finish("pnc_animation_scene_id_integrity_smoke")
