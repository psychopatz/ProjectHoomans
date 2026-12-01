local T = require "tests/support/test"

T.addPackagePaths({
    { "ProjectHoomans", "shared" },
    { "PsychopatzCore", "common" },
})

-- 1. Verify editable LiveBodyControl modules do not write read-only "alerted".
local stateCoreSrc = T.read(
    "ProjectHoomans",
    "shared",
    "PNC/Core/Pathing/PNC_LiveBodyControl/PNC_LiveBodyControl_State_Core.lua"
)
local safetySrc = T.read(
    "ProjectHoomans",
    "shared",
    "PNC/Core/Pathing/PNC_LiveBodyControl/PNC_LiveBodyControl_Safety.lua"
)
T.falsy(string.find(stateCoreSrc, 'setVariable("alerted"', 1, true),
    "State_Core must not call setVariable(\"alerted\"")
T.falsy(string.find(safetySrc, 'setVariable("alerted"', 1, true),
    "Safety must not call setVariable(\"alerted\"")

-- 2. Verify CoreGroupTraversalBridge.SyncMemberLivePosition works on both
-- canonical GroupRoute.Normalize routes (with cumulative) and legacy routes.
PNC = {
    Core = { Now = function() return 50000 end },
}
local GroupRoute = require "PsychopatzCore/World/SurvivorWorld/Traversal/PsychopatzSurvivorWorldGroupRoute"
local Bridge = require "PNC/Core/Director/PNC_CoreGroupTraversalBridge"

local canonicalRoute = GroupRoute.Normalize({
    { x = 100, y = 100, z = 0 },
    { x = 200, y = 100, z = 0 },
    { x = 200, y = 200, z = 0 },
}, { x = 100, y = 100, z = 0 }, { x = 200, y = 200, z = 0 })

local group = {
    id = "grp_phase0_canonical",
    journey = {
        state = "en_route",
        distanceTravelled = 0,
        distanceTotal = canonicalRoute.totalDistance,
        speed = 50,
        lastAdvancedAt = 10,
        route = canonicalRoute,
    },
}
local okCanon, reasonCanon = Bridge.SyncMemberLivePosition(group, 160, 100, 0, 11)
T.truthy(okCanon, "canonical route sync must succeed: " .. tostring(reasonCanon))
T.near(group.journey.distanceTravelled, 60, 0.01, "canonical distance advanced")

-- Legacy route missing route.cumulative must also backfill and sync.
local legacyGroup = {
    id = "grp_phase0_legacy",
    journey = {
        state = "en_route",
        distanceTravelled = 0,
        distanceTotal = 200,
        speed = 50,
        lastAdvancedAt = 10,
        route = {
            points = {
                { x = 100, y = 100, z = 0 },
                { x = 200, y = 100, z = 0 },
                { x = 300, y = 100, z = 0 },
            },
            totalDistance = 200,
        },
    },
}
local okLegacy, reasonLegacy = Bridge.SyncMemberLivePosition(legacyGroup, 240, 100, 0, 11)
T.truthy(okLegacy, "legacy route without cumulative must backfill and sync: " .. tostring(reasonLegacy))
T.near(legacyGroup.journey.distanceTravelled, 140, 0.01, "legacy distance advanced")

-- 3. Verify BehaviorFlee.Step dispatches via BehaviorCommon.MoveRecord.
local moveCalls = {}
local mockBody = { id = "body_flee" }
PNC.Registry = {
    GetLiveZombie = function(id)
        if id == "npc_flee_1" then return mockBody end
        return nil
    end,
}
PNC.BehaviorCommon = {
    MoveRecord = function(record, zombie, tx, ty, tz, mode, stopDist, reason)
        moveCalls[#moveCalls + 1] = {
            record = record,
            zombie = zombie,
            tx = tx,
            ty = ty,
            tz = tz,
            mode = mode,
            stopDist = stopDist,
            reason = reason,
        }
        return true, "ok"
    end,
}
local Flee = require "PNC/Core/Behaviors/PNC_Behavior_Flee"
local fleeRecord = { id = "npc_flee_1", alive = true, x = 110, y = 100, z = 0 }
Flee.StartFlee(fleeRecord, { threatX = 100, threatY = 100, reason = "morale_break" }, 50000)
local stepped, stepReason = Flee.Step(fleeRecord, 50050)
T.truthy(stepped and stepReason == "fleeing", "BehaviorFlee.Step runs")
T.equal(#moveCalls, 1, "BehaviorCommon.MoveRecord called once")
T.equal(moveCalls[1].zombie, mockBody, "resolved body passed to MoveRecord")
T.equal(moveCalls[1].mode, "run", "flee dispatches run mode")
T.equal(moveCalls[1].reason, "flee", "flee dispatches flee reason")

-- 4. Verify PNC_Animation_UpperAction never sets read-only "alerted" and never
--    indexes opaque Build 42 AdvancedAnimator userdata.
local upperSrc = T.read(
    "ProjectHoomans",
    "shared",
    "PNC/Core/Visuals/PNC_Animation/PNC_Animation_UpperAction.lua"
)
T.falsy(string.find(upperSrc, 'setVariable("alerted"', 1, true),
    "UpperAction must not call setVariable(\"alerted\"")
T.load("ProjectHoomans", "shared", "PNC/Core/Visuals/PNC_Animation/PNC_Animation_UpperAction.lua")
local opaqueAnimator = setmetatable({}, {
    __index = function()
        error("attempted index of opaque AdvancedAnimator userdata")
    end,
})
local upperVars = {}
local upperMockZombie = {
    setVariable = function(_, k, v) upperVars[k] = v end,
    getVariableString = function(_, k) return upperVars[k] end,
    getAdvancedAnimator = function() return opaqueAnimator end,
}
local layered = PNC.Animation.SyncUpperAction(upperMockZombie, "PNC_LoadPistol", true)
T.equal(layered, false, "SyncUpperAction returns false so bumped reload fallback stays active")
T.equal(upperVars.PNCUpperAction, "LoadPistol", "SyncUpperAction sets PNCUpperAction")
T.equal(upperVars.alerted, nil, "SyncUpperAction never writes alerted variable")
local cleared = PNC.Animation.SyncUpperAction(upperMockZombie, nil, false)
T.equal(cleared, true, "SyncUpperAction clears PNCUpperAction cleanly")
T.equal(upperVars.PNCUpperAction, "", "SyncUpperAction resets PNCUpperAction to empty")

T.finish("pnc_phase0_hotfixes_smoke")
