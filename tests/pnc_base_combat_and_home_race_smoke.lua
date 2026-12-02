-- Regression smoke proving:
-- 1. colony_home colonists with a 1-tile interior slot radius engage enemies on/near base
--    (COLONY_HOME_ENGAGE_RADIUS = 12 + anywhere inside base zone via IsWithinHome).
-- 2. SetAtHome + BehaviorAtHome.normalize preserve homeZoneId/stockpileNodeId so building
--    a stockpile never triggers an Idle -> Returning Home -> Idle loop.
-- 3. EnsureHomeAnchor never starts return_home travel while ThreatGuard / combat is active.
-- 4. Local return_home travel near/inside base enters unified ThreatGuard defense.
-- 5. ThreatGuard O(1) idle throttle skips scans, urgent signals wake immediately (0ms),
--    and SpatialIndex 0-zombie fast-path skips redundant zombie perception sweeps.

local T = require "tests/support/test"
T.addPackagePaths()

local now = 10000
local engagements = 0
local immediateZombieScans = 0
local proximityZombieScans = 0
local spatialZombies = {}
local activeTarget = nil
local sendHomeCalls = 0

local baseZoneGeometry = {
    bounds = { minX = 100, maxX = 140, minY = 100, maxY = 140, z = 0 },
}

package.preload["PsychopatzCore/World/PC_ZoneRegistry"] = function()
    return {
        get = function(id)
            if id == "zone:base-1" then
                return { id = id, geometry = baseZoneGeometry, revision = 1 }
            end
            return nil
        end,
    }
end
package.preload["PsychopatzCore/World/PC_GridRegion"] = function()
    return {
        containsXY = function(geom, x, y)
            local b = geom and geom.bounds
            if not b then return false end
            return x >= b.minX and x <= b.maxX and y >= b.minY and y <= b.maxY
        end,
        containsPoint = function(geom, x, y)
            local b = geom and geom.bounds
            if not b then return false end
            return x >= b.minX and x <= b.maxX and y >= b.minY and y <= b.maxY
        end,
    }
end

local normalizers = {}
PNC = {
    Const = {
        ORDER_CAMP = "camp",
        ORDER_GUARD = "guard",
        ORDER_PATROL = "patrol",
        ORDER_ROAM = "roam",
        ORDER_FOLLOW = "follow",
        ORDER_TRAVEL = "travel",
        ORDER_IDLE = "idle",
        ORDER_LUMBER = "lumber",
        ORDER_FISHING = "fishing",
        ORDER_SCAVENGE = "scavenge",
        ATTACK_TYPE_AUTO = "auto",
        ATTACK_TYPE_NONE = "none",
        CAMP_ENGAGE_RADIUS = 3,
        CAMP_RADIUS = 3,
        GUARD_ENGAGE_RADIUS = 3,
        GUARD_RADIUS = 3,
        COLONY_HOME_ENGAGE_RADIUS = 12,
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
    BaseService = {
        Get = function(id)
            if id == "base-1" then
                return { id = "base-1", baseZoneId = "zone:base-1", factionId = "fac-1" }
            end
            return nil
        end,
        FindByColony = function() return nil end,
    },
    StockpileAccessService = {
        -- Stockpile now exists (just built!)
        FindNearest = function() return { id = "node-1", x = 105, y = 105, z = 0 } end,
    },
    OrderSystem = {
        RegisterNormalizer = function(kind, fn) normalizers[kind] = fn end,
        SetOrder = function(record, spec)
            if type(spec) == "table" and normalizers[spec.kind] then
                record.orderSpec = normalizers[spec.kind](record, spec)
            else
                record.orderSpec = spec
            end
        end,
    },
    JobSystem = { RegisterOrder = function() end },
    BehaviorRegistry = { Register = function() end },
    Registry = { MarkDirty = function() end },
    Animation = { Apply = function() end },
    SpatialIndex = {
        QueryZombies = function() return spatialZombies end,
    },
    Perception = {
        IsActualZombieTarget = function(v) return v and v.kind == "zombie" end,
        FindProximityZombieAlert = function()
            proximityZombieScans = proximityZombieScans + 1
            return activeTarget
        end,
    },
    BehaviorTargeting = {
        UpdateTargetFromWorld = function(_, cur) return activeTarget or cur end,
        ResolveImmediateZombieThreat = function()
            immediateZombieScans = immediateZombieScans + 1
            return activeTarget
        end,
    },
    BehaviorCompanion = {
        Internal = {
            ResolveThreatTarget = function() return activeTarget end,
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
        MoveRecord = function() end,
    },
    AnimationScenes = {
        Interrupt = function() return true end,
    },
}

T.load("ProjectHoomans", "shared", "PNC/Core/Behaviors/PNC_Behavior_AtHome.lua")
PNC.HomeDutyService = { Internal = {} }
T.load("ProjectHoomans", "server", "PNC/Production/HomeDutyService/PNC_HomeDutyService_Core.lua")
T.load("ProjectHoomans", "server", "PNC/Production/HomeDutyService/PNC_HomeDutyService_Queries.lua")
PNC.HomeDutyService.SendHome = function()
    sendHomeCalls = sendHomeCalls + 1
    return true, "RETURNING_HOME"
end
local ThreatGuard = T.load("ProjectHoomans", "shared",
    "PNC/Core/Behaviors/ThreatGuard/PNC_BehaviorThreatGuard.lua")

-- ---------------------------------------------------------------------------
-- 1. Stockpile built -> SetAtHome + normalize preserve homeZoneId -> NO Returning Home loop!
-- ---------------------------------------------------------------------------
local colonist = {
    id = "colonist-def-1",
    alive = true,
    attackType = "auto",
    x = 110, y = 110, z = 0,
    runtime = { homeBaseId = "base-1" },
}
local base = PNC.BaseService.Get("base-1")
-- Non-slot zone anchor (just like ZoneInteriorPoint fallback or OnTravelFailed)
local okHome = PNC.HomeDutyService.Internal.SetAtHome(colonist, base, {
    x = 110, y = 110, z = 0, radius = 3, homeZoneId = "zone:base-1",
})
T.equal(okHome, true, "SetAtHome succeeds")
T.equal(colonist.orderSpec.homeZoneId, "zone:base-1",
    "BehaviorAtHome.normalize preserves homeZoneId after SetAtHome")
T.equal(PNC.HomeDutyService.Internal.HomeAnchorInZone(colonist, base), true,
    "HomeAnchorInZone stays true even when a stockpile exists")
local ensOk, ensState = PNC.HomeDutyService.EnsureHomeAnchor(colonist, "base-1", "idle")
T.equal(ensOk, true, "EnsureHomeAnchor accepts valid home anchor")
T.equal(ensState, "AT_HOME", "EnsureHomeAnchor stays AT_HOME instead of flashing RETURNING_HOME")
T.equal(sendHomeCalls, 0, "zero spurious SendHome calls when already at home with stockpile")

-- ---------------------------------------------------------------------------
-- 2. colony_home with 1-tile interior slot engages enemy 8 tiles away & enemy inside base 20 tiles away
-- ---------------------------------------------------------------------------
colonist.orderSpec = normalizers.colony_home(colonist, {
    kind = "colony_home", baseId = "base-1", x = 110, y = 110, z = 0,
    radius = 1, hasSlot = true, homeZoneId = "zone:base-1",
})
local ctx = ThreatGuard.Internal.ResolveContext(colonist)
T.truthy(ctx ~= nil, "colony_home resolves ThreatGuard context")
T.equal(ctx.radius, 12, "colony_home uses COLONY_HOME_ENGAGE_RADIUS (12), NOT 1-tile slot radius")
T.equal(ctx.baseId, "base-1", "colony_home ThreatGuard context attaches baseId")

-- Enemy 8 tiles away (would have failed 1-tile and 3-tile leash before fix!)
local nearEnemy = {
    kind = "zombie", zombieId = 501, x = 118, y = 110, z = 0,
    visible = true, threatening = true,
}
T.equal(ThreatGuard.Internal.IsThreat(nearEnemy, ctx), true,
    "enemy 8 tiles away on base is eligible threat")

-- Enemy 22 tiles away, still inside base zone (100..140)
local farBaseEnemy = {
    kind = "zombie", zombieId = 502, x = 132, y = 110, z = 0,
    visible = true, threatening = true,
}
T.equal(ThreatGuard.Internal.IsThreat(farBaseEnemy, ctx), true,
    "enemy 22 tiles away inside base zone is eligible via IsWithinHome")

-- Engage through ThreatGuard.Tick!
spatialZombies = { { id = 501 } }
activeTarget = nearEnemy
T.equal(ThreatGuard.Tick(colonist, {}, now), true,
    "idle colonist at base immediately engages enemy 8 tiles away")
T.equal(colonist.activeBehavior, "CombatGuard:engaged",
    "colonist enters CombatGuard:engaged")
T.equal(engagements, 1, "shared combat engagement pipeline invoked")

-- EnsureHomeAnchor MUST NOT fire SendHome while combat/ThreatGuard is active!
colonist.x = 142 -- stepped 2 tiles outside base edge while fighting
local combatEnsOk, combatEnsReason = PNC.HomeDutyService.EnsureHomeAnchor(
    colonist, "base-1", "idle_home_anchor")
T.equal(combatEnsOk, false, "EnsureHomeAnchor yields while ThreatGuard active")
T.equal(combatEnsReason, "COMBAT_ACTIVE", "reports COMBAT_ACTIVE")
T.equal(sendHomeCalls, 0, "combat active blocks spurious SendHome")

-- ---------------------------------------------------------------------------
-- 3. Local return_home travel near/inside base enters unified ThreatGuard defense
-- ---------------------------------------------------------------------------
local returningColonist = {
    id = "colonist-ret-2",
    alive = true,
    attackType = "auto",
    x = 108, y = 108, z = 0,
    runtime = {},
    orderSpec = { kind = "travel", journeyId = "j-home-1" },
    travel = {
        journeyId = "j-home-1",
        state = "en_route",
        destination = { x = 110, y = 110, z = 0 },
        metadata = { purpose = "return_home", baseId = "base-1" },
    },
}
local retCtx = ThreatGuard.Internal.ResolveContext(returningColonist)
T.truthy(retCtx ~= nil and retCtx.source == "return_home",
    "local return_home travel near base is admitted into unified ThreatGuard")
T.equal(ThreatGuard.Tick(returningColonist, {}, now), true,
    "returning colonist near base immediately defends against enemy on base")
T.equal(engagements, 2, "returning colonist engages through unified combat pipeline")

-- ---------------------------------------------------------------------------
-- 4. Performance: SpatialIndex 0-zombie fast-path + O(1) idle throttle + 0ms urgent wakeup
-- ---------------------------------------------------------------------------
local calmColonist = {
    id = "colonist-calm-3",
    alive = true,
    attackType = "auto",
    x = 112, y = 112, z = 0,
    runtime = {},
    orderSpec = normalizers.colony_home(colonist, {
        kind = "colony_home", baseId = "base-1", x = 112, y = 112, z = 0,
        radius = 1, hasSlot = true, homeZoneId = "zone:base-1",
    }),
}
spatialZombies = {}
activeTarget = nil
local immBefore, proxBefore = immediateZombieScans, proximityZombieScans
T.equal(ThreatGuard.Tick(calmColonist, {}, now), false, "no threat in calm base")
T.equal(immediateZombieScans, immBefore,
    "SpatialIndex 0-zombie fast-path skips ResolveImmediateZombieThreat")
T.equal(proximityZombieScans, proxBefore,
    "SpatialIndex 0-zombie fast-path skips FindProximityZombieAlert")
T.truthy((calmColonist.runtime.threatGuardNextScanAt or 0) >= now + 350,
    "nextScanAt scheduled with per-NPC stagger")

-- Next tick inside throttle window: O(1) fast-out without re-scanning
local queriesBefore = immediateZombieScans + proximityZombieScans
T.equal(ThreatGuard.Tick(calmColonist, {}, now + 50), false,
    "idle tick inside scan throttle returns false in O(1)")
T.equal(immediateZombieScans + proximityZombieScans, queriesBefore,
    "zero zombie scans inside throttle window")

-- Urgent zombieAttacker wakes IMMEDIATELY (0ms) even inside throttle window!
calmColonist.runtime.zombieAttacker = { zombieId = 501, observedAt = now + 55 }
activeTarget = nearEnemy
T.equal(ThreatGuard.Tick(calmColonist, {}, now + 55), true,
    "urgent zombieAttacker bypasses scan throttle with 0ms latency")
T.equal(engagements, 3, "urgent threat immediately enters combat")

T.finish("pnc_base_combat_and_home_race_smoke")
