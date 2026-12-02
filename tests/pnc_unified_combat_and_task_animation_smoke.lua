-- Regression smoke proving:
-- 1. Base-Wide Shared Threat Alert Bus (WorkBlackboard + ThreatGuard): 10 colonists on
--    a base share 1 discovery scan; defenders 2..10 wake at 0ms even inside throttle
--    and engage in O(1) without running duplicate SpatialIndex/perception sweeps.
-- 2. Unified long-distance Travel combat in ThreatGuard: en_route travelers engage
--    hostile NPCs & close zombies via ThreatGuard, and yield when fleeingFromThreat.
-- 3. Generalized PNC.TaskAnimation.StopForWorker cleans scavenge.rip, sceneActionProps,
--    LootPosition, and work AnimSet variables across Work, Scavenge, and Medical.

local T = require "tests/support/test"
T.addPackagePaths()

local now = 20000
local spatialQueries = 0
local immediateZombieScans = 0
local immediateNpcScans = 0
local engagements = 0
local stopCalls = 0
local activeZombie = {
    kind = "zombie", zombieId = 777, x = 115, y = 115, z = 0,
    visible = true, threatening = true,
}
local activeHostileNpc = nil

local baseZoneGeometry = {
    bounds = { minX = 100, maxX = 140, minY = 100, maxY = 140, z = 0 },
}

package.preload["PsychopatzCore/World/PC_ZoneRegistry"] = function()
    return {
        get = function(id)
            if id == "zone:base-1" then return { id = id, geometry = baseZoneGeometry } end
            return nil
        end,
    }
end
package.preload["PsychopatzCore/World/PC_GridRegion"] = function()
    return {
        containsXY = function(g, x, y)
            local b = g and g.bounds
            return b ~= nil and x >= b.minX and x <= b.maxX and y >= b.minY and y <= b.maxY
        end,
    }
end
package.preload["PsychopatzCore/Collections/PC_Util"] = function()
    return { sort = table.sort }
end

PNC = {
    Const = {
        ORDER_CAMP = "camp",
        ORDER_GUARD = "guard",
        ORDER_PATROL = "patrol",
        ORDER_ROAM = "roam",
        ORDER_FOLLOW = "follow",
        ORDER_TRAVEL = "travel",
        ORDER_IDLE = "idle",
        ATTACK_TYPE_AUTO = "auto",
        ATTACK_TYPE_NONE = "none",
        GUARD_ENGAGE_RADIUS = 3,
        GUARD_RADIUS = 3,
        COLONY_HOME_ENGAGE_RADIUS = 12,
        TRAVEL_IMMEDIATE_ENGAGE_RADIUS = 5.5,
        TARGET_IMMEDIATE_THREAT_RADIUS = 6,
        THREAT_GUARD_SCAN_MS = 350,
        THREAT_GUARD_VALIDATE_MS = 250,
        THREAT_GUARD_RELEASE_GRACE_MS = 900,
    },
    Core = {
        Now = function() return now end,
        Distance = function(x1, y1, x2, y2)
            local dx, dy = (x1 or 0) - (x2 or 0), (y1 or 0) - (y2 or 0)
            return math.sqrt(dx * dx + dy * dy)
        end,
    },
    Translation = { GetKey = function(k) return tostring(k) end },
    HomeDutyService = {
        IsWithinHome = function(_, x, y, _, baseId)
            return baseId == "base-1" and x >= 100 and x <= 140 and y >= 100 and y <= 140
        end,
    },
    SpatialIndex = {
        QueryZombies = function()
            spatialQueries = spatialQueries + 1
            return activeZombie and { { id = 777 } } or {}
        end,
    },
    Perception = {
        IsActualZombieTarget = function(v) return v and v.kind == "zombie" end,
    },
    BehaviorTargeting = {
        UpdateTargetFromWorld = function(_, cur)
            if cur and cur.zombieId == 777 then return activeZombie end
            return cur
        end,
        ResolveImmediateNPCThreat = function()
            immediateNpcScans = immediateNpcScans + 1
            return activeHostileNpc
        end,
        ResolveImmediateZombieThreat = function()
            immediateZombieScans = immediateZombieScans + 1
            return activeZombie
        end,
    },
    BehaviorCompanion = {
        Internal = {
            ResolveThreatTarget = function() return activeZombie end,
            EngageResolvedTarget = function(rec, _, resolved)
                engagements = engagements + 1
                rec.runtime.target = resolved
                return true
            end,
        },
    },
    BehaviorCommon = {
        SetCombatDebug = function() end,
        SetCombatTarget = function(rec, resolved)
            rec.runtime.target = resolved
            return true
        end,
        ClearCombatTarget = function(rec)
            rec.runtime.target = nil
            rec.runtime.inCombatUntil = 0
        end,
        HaltMovement = function() end,
    },
    AnimationScenes = {
        Register = function() end,
        Get = function(id)
            if id == "scavenge.rip" then return { id = id, category = "scavenge" } end
            return nil
        end,
        Stop = function(rec)
            if rec and rec.runtime and rec.runtime.animationScene then
                stopCalls = stopCalls + 1
                rec.runtime.animationScene = nil
                return true
            end
            return false
        end,
        Interrupt = function() return true end,
    },
}

local Blackboard = T.load("ProjectHoomans", "server", "PNC/Production/PNC_WorkBlackboard.lua")
local ThreatGuard = T.load("ProjectHoomans", "shared",
    "PNC/Core/Behaviors/ThreatGuard/PNC_BehaviorThreatGuard.lua")
T.load("ProjectHoomans", "shared", "PNC/Core/Production/PNC_WorkAnimationScenes.lua")

-- ---------------------------------------------------------------------------
-- 1. Base-Wide Shared Threat Alert Bus: 10 defenders, only 1 full scan!
-- ---------------------------------------------------------------------------
local defenders = {}
for i = 1, 10 do
    defenders[i] = {
        id = string.format("base-def-%02d", i),
        alive = true,
        attackType = "auto",
        x = 110 + (i % 5),
        y = 110 + math.floor(i / 5),
        z = 0,
        runtime = {
            homeBaseId = "base-1",
            -- Defenders 2..10 are inside their scan throttle window!
            threatGuardNextScanAt = (i == 1) and 0 or (now + 300),
        },
        orderSpec = {
            kind = "colony_home", baseId = "base-1",
            x = 110, y = 110, z = 0, radius = 1, hasSlot = true, homeZoneId = "zone:base-1",
        },
    }
end

-- Defender 1 scans once and publishes base threat alert onto WorkBlackboard
T.equal(ThreatGuard.Tick(defenders[1], {}, now), true, "defender 1 acquires zombie on base")
T.equal(spatialQueries, 1, "defender 1 performs 1 SpatialIndex query")
T.equal(immediateZombieScans, 1, "defender 1 performs 1 immediate zombie scan")
T.truthy(Blackboard.GetBaseThreat("base-1", now) ~= nil,
    "base threat published to WorkBlackboard")

-- Defenders 2..10 wake up at 0ms (despite throttle!) and engage in O(1) via shared alert!
for i = 2, 10 do
    T.equal(ThreatGuard.Tick(defenders[i], {}, now), true,
        "defender " .. i .. " wakes immediately from shared base alert")
end
T.equal(engagements, 10, "all 10 base defenders engaged threat")
T.equal(spatialQueries, 1,
    "defenders 2..10 perform 0 additional SpatialIndex queries (shared alert fast-path)")
T.equal(immediateZombieScans, 1,
    "defenders 2..10 perform 0 additional immediate zombie scans")

-- Alert expires cleanly after TTL
T.equal(Blackboard.GetBaseThreat("base-1", now + 3000), nil,
    "ephemeral base threat alert expires after TTL")

-- Opt-in perimeter early-warning hook: disabled by default, publishes when enabled
local mockZ = { getID = function() return 901 end, getX = function() return 105 end, getY = function() return 105 end, getZ = function() return 0 end }
T.equal(Blackboard.ObserveBasePerimeterThreat("base-1", mockZ, 105, 105, 0, now + 3100), nil,
    "perimeter early warning is opt-in (no-op by default)")
Blackboard.PERIMETER_EARLY_WARNING_ENABLED = true
local perimAlert = Blackboard.ObserveBasePerimeterThreat("base-1", mockZ, 105, 105, 0, now + 3100)
T.truthy(perimAlert ~= nil and perimAlert.zombieId == 901,
    "perimeter early warning publishes base threat when enabled")
Blackboard.PERIMETER_EARLY_WARNING_ENABLED = false
Blackboard.ClearBaseThreat("base-1")

-- Durable StandingOrder survives transient work order even when previousOrder is nil
T.load("ProjectHoomans", "shared", "PNC/Core/Orders/PNC_OrderSystem_Base.lua")
T.load("ProjectHoomans", "shared", "PNC/Core/Orders/PNC_OrderSystem_Transition.lua")
PNC.OrderSystem.RegisterNormalizer("colony_home", function(_, s) return s end)
PNC.OrderSystem.RegisterNormalizer("production_work", function(_, s) return s end)
local standingRec = { id = "col-stand-1", anchorX = 110, anchorY = 110, anchorZ = 0, runtime = {} }
PNC.OrderSystem.SetOrder(standingRec, { kind = "colony_home", baseId = "base-1", x = 110, y = 110, z = 0, homeZoneId = "zone:base-1" })
PNC.OrderSystem.SetOrder(standingRec, { kind = "production_work", workOrderId = "w1", operation = "CONSTRUCT" })
T.equal(standingRec.standingOrder.kind, "colony_home",
    "durable standingOrder preserved across transient production_work")
PNC.OrderSystem.RestoreStandingOrder(standingRec, nil)
T.equal(standingRec.orderSpec.kind, "colony_home",
    "RestoreStandingOrder recovers colony_home even when previousOrder is nil")
T.equal(standingRec.orderSpec.homeZoneId, "zone:base-1",
    "RestoreStandingOrder preserves homeZoneId")

-- ---------------------------------------------------------------------------
-- 2. Unified Long-Distance Travel Combat in ThreatGuard + Flee Yield
-- ---------------------------------------------------------------------------
activeZombie = nil
activeHostileNpc = {
    kind = "npc", id = "bandit-9", x = 502, y = 500, z = 0,
    visible = true, threatening = true,
}
local traveler = {
    id = "traveler-1",
    alive = true,
    attackType = "auto",
    x = 500, y = 500, z = 0,
    runtime = {},
    orderSpec = { kind = "travel", journeyId = "j-long-1" },
    travel = {
        journeyId = "j-long-1",
        state = "en_route",
        destination = { x = 900, y = 900, z = 0 },
        metadata = { purpose = "expedition" },
    },
}
local travelCtx = ThreatGuard.Internal.ResolveContext(traveler)
T.truthy(travelCtx ~= nil and travelCtx.source == "travel",
    "long-distance en_route traveler admitted into unified ThreatGuard")
T.equal(ThreatGuard.Tick(traveler, {}, now), true,
    "long-distance traveler engages hostile bandit via unified ThreatGuard")
T.equal(traveler.activeBehavior, "CombatGuard:engaged",
    "traveler enters CombatGuard:engaged against hostile NPC")

-- When TravelTactics activates horde retreat (fleeingFromThreat = true), ThreatGuard yields!
local fleeingTraveler = {
    id = "traveler-flee-2",
    alive = true,
    attackType = "auto",
    x = 500, y = 500, z = 0,
    runtime = { fleeingFromThreat = true },
    orderSpec = { kind = "travel", journeyId = "j-long-2" },
    travel = {
        journeyId = "j-long-2",
        state = "en_route",
        destination = { x = 900, y = 900, z = 0 },
    },
}
T.equal(ThreatGuard.Internal.ResolveContext(fleeingTraveler), nil,
    "ThreatGuard yields to horde retreat when fleeingFromThreat is true")

-- ---------------------------------------------------------------------------
-- 3. Generalized PNC.TaskAnimation teardown for Scavenge & Medical
-- ---------------------------------------------------------------------------
T.truthy(PNC.TaskAnimation == PNC.WorkAnimation,
    "PNC.TaskAnimation unified facade exported")
local vars = { LootPosition = "Low", PNCWorkOperation = "CONSTRUCT", PNCLumbering = true }
local body = {
    setVariable = function(_, k, v) vars[k] = v end,
}
local scavRec = {
    id = "scav-1",
    runtime = {
        animationScene = { id = "scavenge.rip", reason = "world_item_rip_bandage" },
        sceneActionProps = { secondary = "Base.RippedSheets" },
    },
}
local stopped = PNC.TaskAnimation.StopForWorker(scavRec, body, "combat_preempt")
T.equal(stopped, true, "TaskAnimation.StopForWorker stops scavenge.rip")
T.equal(scavRec.runtime.animationScene, nil, "scavenge scene cleared")
T.equal(scavRec.runtime.sceneActionProps, nil, "sceneActionProps cleared")
T.equal(vars.LootPosition, "", "LootPosition variable cleared")
T.equal(vars.PNCWorkOperation, "", "PNCWorkOperation variable cleared")
T.equal(vars.PNCLumbering, false, "PNCLumbering variable cleared")
T.equal(stopCalls, 1, "AnimationScenes.Stop invoked once")

T.finish("pnc_unified_combat_and_task_animation_smoke")
