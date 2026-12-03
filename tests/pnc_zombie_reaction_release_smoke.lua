local T = require "tests/support/test"

local FILE =
    T.path("ProjectHoomans", "shared", "PNC/Core/")
    .. "Combat/PNC_Combat_ZombieReaction.lua"

local now = 1000
local actionState = "hitreaction"
local staggerBack = false
local bumpDone = true
local bumpType = ""
local hitReaction = ""
local delayTimer = 1
local reportedEvents = {}
local modData = {}

PNC = {
    Core = {
        Now = function() return now end,
    },
}

local attacker = {
    getX = function() return 0 end,
    getY = function() return 0 end,
}
local target = {
    isDead = function() return false end,
    getModData = function() return modData end,
    getX = function() return 1 end,
    getY = function() return 0 end,
    getZ = function() return 0 end,
    getHealth = function() return 1 end,
    setHealth = function() end,
    getActionStateName = function() return actionState end,
    setAttackedBy = function() end,
    setHitForce = function() end,
    setHitReaction = function(_, value) hitReaction = value end,
    setStaggerBack = function(_, value) staggerBack = value end,
    setBumpDone = function(_, value) bumpDone = value end,
    setVariable = function() end,
    setBumpType = function(_, value) bumpType = value end,
    getBumpType = function() return bumpType end,
    setStateEventDelayTimer = function(_, value) delayTimer = value end,
    reportEvent = function(_, eventName)
        reportedEvents[#reportedEvents + 1] = eventName
    end,
}

T.load(FILE)

-- 1. Valid vanilla hit reaction enters hitreaction cleanly without BumpType("stagger").
T.truthy(PNC.CombatZombieReaction.ApplyReplicatedHit(
    attacker,
    target,
    {
        kind = "melee",
        hitReaction = "HeadLeft",
        stagger = false,
        settleMs = 520,
    }
))
T.equal(hitReaction, "HeadLeft",
    "replicated melee hit did not apply valid vanilla HitReaction")
T.equal(staggerBack, false,
    "replicated HitReaction should not also latch staggerBack")
T.equal(bumpType, "",
    "replicated HitReaction must not override BumpType with stagger")
T.equal(reportedEvents[#reportedEvents], "wasHit",
    "replicated HitReaction did not signal wasHit")
T.truthy(modData.PNC_CombatReaction ~= nil,
    "replicated reaction did not register a release lease")
T.truthy(PNC.CombatZombieReaction.Pump(target, 1050),
    "reaction ended before its minimum engine ownership window")

actionState = "walktoward"
T.truthy(not PNC.CombatZombieReaction.Pump(target, 1120),
    "reaction retained AI ownership after the engine returned to walking")
T.truthy(not staggerBack and bumpDone and bumpType == "",
    "reaction release left zombie stagger/bump flags active")
T.truthy(hitReaction == "" and delayTimer == 0,
    "reaction release left engine hit state inputs latched")
T.truthy(modData.PNC_CombatReaction == nil,
    "reaction lease survived its engine-state exit")

-- 2. Invalid "HitReaction" string is rejected and falls back cleanly to staggerback.
now = 2000
actionState = "staggerback"
delayTimer = 1
T.truthy(PNC.CombatZombieReaction.ApplyReplicatedHit(
    attacker,
    target,
    {
        kind = "melee",
        hitReaction = "HitReaction",
        stagger = true,
        settleMs = 200,
    }
))
T.equal(hitReaction, "",
    "invalid HitReaction string must not be written to zombie")
T.equal(staggerBack, true,
    "fallback stagger reaction did not latch staggerBack")
T.equal(bumpType, "",
    "fallback stagger reaction must not override BumpType")
T.truthy(not PNC.CombatZombieReaction.Pump(target, 2201),
    "stuck reaction survived its hard timeout")
T.truthy(not staggerBack and bumpDone and bumpType == "",
    "hard timeout did not restore zombie AI inputs")
T.equal(delayTimer, 0,
    "hard timeout did not clear state event delay timer")

-- 3. Genuine knockdown / falldown is not prematurely wiped by lease expiration.
now = 3000
actionState = "falldown"
hitReaction = "HeadTop"
delayTimer = 1
T.truthy(PNC.CombatZombieReaction.ApplyReplicatedHit(
    attacker,
    target,
    {
        kind = "melee",
        hitReaction = "HeadTop",
        knockdown = true,
        settleMs = 200,
    }
))
T.truthy(not PNC.CombatZombieReaction.Pump(target, 3201),
    "expired knockdown lease did not release PNC tracking")
T.equal(hitReaction, "HeadTop",
    "genuine falldown should not have HitReaction prematurely cleared")
T.equal(delayTimer, 1,
    "genuine falldown should not have state event delay timer wiped")
T.equal(modData.PNC_CombatReaction, nil,
    "expired knockdown lease remained in modData")

T.finish("pnc_zombie_reaction_release_smoke")
