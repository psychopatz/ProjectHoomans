-- Regression smoke proving:
-- 1. CoreActorExtension persists and restores active return-home travel journeys
--    (including standingOrder=colony_home & runtime.homeState=RETURNING_HOME)
--    and repairs legacy dangling travel orders without losing colony_home.
-- 2. HomeDutyService.SendHome replaces stale standingOrder=follow with
--    colony_home and clears active WorldItemService intents.
-- 3. PersistenceCoordinator.Pump flushes dirty CoreStore on dedicated servers.
-- 4. WorldItemService blocks corpse-rip / autonomous scavenge while returning home
--    (orderSpec.kind == "travel"), BehaviorSystem TickOwnership yields to active
--    world_item leases (preventing AtHome/Travel tug-of-war), ActivityStatus
--    prioritizes world_item above at_home, and Travel watchdog respects active
--    SelfBandage pauses.

local T = require "tests/support/test"
T.addPackagePaths({
    { "PsychopatzCore", "common" },
    { "ProjectHoomans", "shared" },
    { "ProjectHoomans", "server" },
    { "ProjectHoomans", "common_lua" },
})

local now = 100000
isServer = function() return true end
isClient = function() return false end
PsychopatzCore = {
    RuntimeRole = { AllowsServerCode = function() return true end },
    Actors = { RuntimeStore = { Registry = {} } },
}

local function deepCopy(v)
    if type(v) ~= "table" then return v end
    local out = {}
    for k, val in pairs(v) do out[k] = deepCopy(val) end
    return out
end

PNC = {
    Const = {
        ORDER_FOLLOW = "follow",
        ORDER_TRAVEL = "travel",
        ORDER_GUARD = "guard",
        ORDER_ROAM = "roam",
        ORDER_CAMP = "camp",
        ORDER_PATROL = "patrol",
        ORDER_SCAVENGE = "scavenge",
        PRESENCE_LIVE = "live",
        PRESENCE_ABSTRACT = "abstract",
        DEFAULT_HP_MAX = 100,
        ROAM_DEFAULT_RADIUS = 12,
        ROAM_TARGET_RADIUS = 4,
        ROAM_REACHED_DISTANCE = 1,
        ROAM_PAUSE_MIN_MS = 1000,
        ROAM_PAUSE_MAX_MS = 3000,
        TRAVEL_SCHEMA_VERSION = 1,
        TRAVEL_ARRIVAL_RADIUS = 1,
        TRAVEL_JOURNEY_WATCHDOG_INTERVAL_MS = 1000,
        TRAVEL_JOURNEY_STALL_TIMEOUT_MS = 5000,
        TRAVEL_JOURNEY_WATCHDOG_MAX_FAILURES = 1,
    },
    Core = {
        Now = function() return now end,
        DeepCopy = deepCopy,
        Clamp = function(v, lo, hi)
            v = tonumber(v) or lo
            if v < lo then return lo end
            if v > hi then return hi end
            return v
        end,
        GenerateID = function(prefix) return tostring(prefix) .. "_test_1" end,
        IsAuthority = function() return true end,
        LogWarn = function() end,
    },
    Travel = {
        Route = {
            NormalizePoint = function(pt, rec)
                pt = type(pt) == "table" and pt or {}
                return {
                    x = tonumber(pt.x) or tonumber(rec and rec.x) or 0,
                    y = tonumber(pt.y) or tonumber(rec and rec.y) or 0,
                    z = tonumber(pt.z) or tonumber(rec and rec.z) or 0,
                }
            end,
        },
        Providers = {
            ResolveRoute = function(_, req)
                local o = req.origin or { x = 0, y = 0, z = 0 }
                local d = req.destination or { x = 10, y = 0, z = 0 }
                local dist = math.sqrt((d.x - o.x) ^ 2 + (d.y - o.y) ^ 2)
                return { totalDistance = dist, points = { o, d }, schemaVersion = 1 }, "corridor"
            end,
            ResolveSpeed = function() return 10, "walk" end,
        },
        Arrivals = {
            Normalize = function(a) return type(a) == "table" and deepCopy(a) or { type = "roam" } end,
        },
    },
    Registry = {
        Data = {},
        DirtyByID = {},
        DirtyDomains = {},
        CoreStoreDirty = false,
        MarkDirty = function(rec) PNC.Registry.DirtyByID[tostring(rec.id)] = true end,
        ForEach = function(fn)
            for _, rec in pairs(PNC.Registry.Data) do fn(rec) end
        end,
        FlushDirty = function() return 0 end,
    },
}

T.load("ProjectHoomans", "shared", "PNC/Core/Travel/PNC_Travel_Model.lua")
T.load("ProjectHoomans", "shared", "PNC/Core/Orders/PNC_OrderSystem_Base.lua")
T.load("ProjectHoomans", "shared", "PNC/Core/Orders/PNC_OrderSystem_Transition.lua")
PNC.OrderSystem.RegisterNormalizer("travel", function(_, spec)
    return { kind = "travel", journeyId = spec and spec.journeyId or nil }
end)
PNC.OrderSystem.RegisterNormalizer("colony_home", function(_, spec)
    return {
        kind = "colony_home",
        baseId = tostring(spec and spec.baseId or ""),
        x = tonumber(spec and spec.x) or 0,
        y = tonumber(spec and spec.y) or 0,
        z = tonumber(spec and spec.z) or 0,
        radius = math.max(1, tonumber(spec and spec.radius) or 3),
        homeZoneId = spec and spec.homeZoneId or nil,
        stockpileNodeId = spec and spec.stockpileNodeId or nil,
    }
end)

local CoreActorExtension = T.load("ProjectHoomans", "shared",
    "PNC/Core/Persistence/PNC_CoreActorExtension.lua")

-- 1. CoreActorExtension round-trips active return_home travel journey
local returningRec = {
    id = "npc_drew_1",
    alive = true,
    recruited = true,
    ownerUsername = "Psychopatz",
    x = 10, y = 10, z = 0,
    anchorX = 10, anchorY = 10, anchorZ = 0,
    presenceState = "live",
    orderSpec = { kind = "travel", journeyId = "journey_home_42" },
    travel = PNC.Travel.Model.New(
        { id = "npc_drew_1", x = 10, y = 10, z = 0, presenceState = "live" },
        {
            journeyId = "journey_home_42",
            origin = { x = 10, y = 10, z = 0 },
            destination = { x = 80, y = 80, z = 0 },
            arrivalRadius = 2,
            ownerRef = "colony_return_home",
            arrivalAction = { type = "colony_home", baseId = "base-1", x = 80, y = 80, z = 0, radius = 2, homeZoneId = "zone:base-1" },
            metadata = { purpose = "return_home", baseId = "base-1", reason = "player_requested" },
        },
        5.0
    ),
    runtime = {},
}

local ext = CoreActorExtension.Encode(returningRec, { world = { location = { position = { x = 10, y = 10, z = 0 } } } })
T.truthy(type(ext) == "table", "CoreActorExtension.Encode produces payload")
T.truthy(type(ext.travel) == "table", "CoreActorExtension.Encode persists active travel journey")
T.equal(ext.travel.journeyId, "journey_home_42", "encoded travel keeps journeyId")
T.equal(CoreActorExtension.RequiresStartupPromotion(ext, {}), true, "active travel requires startup promotion")

local reloaded = {
    id = "npc_drew_1",
    alive = true,
    x = 10, y = 10, z = 0,
    anchorX = 10, anchorY = 10, anchorZ = 0,
    runtime = {},
}
CoreActorExtension.Apply(reloaded, ext)
T.equal(reloaded.orderSpec and reloaded.orderSpec.kind, "travel", "reloaded record keeps travel order")
T.truthy(type(reloaded.travel) == "table", "reloaded record restores travel table")
T.equal(reloaded.travel.state, "en_route", "reloaded travel remains en_route")
T.equal(reloaded.travel.metadata and reloaded.travel.metadata.purpose, "return_home", "reloaded travel keeps return_home metadata")
T.equal(reloaded.runtime.homeState, "RETURNING_HOME", "reloaded runtime restores RETURNING_HOME")
T.equal(reloaded.runtime.homeBaseId, "base-1", "reloaded runtime restores homeBaseId")
T.equal(reloaded.standingOrder and reloaded.standingOrder.kind, "colony_home", "reloaded standingOrder is colony_home, never follow")

-- Legacy save without ext.travel repairs dangling travel order to colony_home
local legacyExt = deepCopy(ext)
legacyExt.travel = nil
local legacyRec = {
    id = "npc_legacy_1",
    alive = true,
    x = 20, y = 20, z = 0,
    anchorX = 20, anchorY = 20, anchorZ = 0,
    affiliation = { communityID = "comm-1" },
    runtime = {},
}
CoreActorExtension.Apply(legacyRec, legacyExt)
T.equal(legacyRec.orderSpec and legacyRec.orderSpec.kind, "colony_home", "dangling legacy travel repairs to colony_home")

-- 2. HomeDutyService.SendHome replaces standingOrder=follow and clears world_item intent
local clearedIntents = {}
PNC.WorldItemService = {
    ClearIntent = function(id, reason)
        clearedIntents[tostring(id)] = reason
        return true
    end,
}
PNC.HomeDutyService = {
    Internal = {
        SetAtHome = function() return true, "AT_HOME" end,
    },
    IsFollowing = function(rec) return rec.orderSpec and rec.orderSpec.kind == "follow" end,
    IsReturningHome = function(rec)
        return rec.travel and rec.travel.state == "en_route"
            and rec.travel.metadata and rec.travel.metadata.purpose == "return_home" or false
    end,
    IsAtHome = function() return false end,
    GetHomePoint = function()
        return { x = 80, y = 80, z = 0, radius = 2, homeZoneId = "zone:base-1" }, nil, { id = "base-1", baseZoneId = "zone:base-1" }
    end,
}
PNC.Travel.Service = {
    Start = function(rec, req)
        local j = PNC.Travel.Model.New(rec, req, 5.0)
        rec.travel = j
        PNC.OrderSystem.SetOrder(rec, { kind = "travel", journeyId = j.journeyId })
        return j
    end,
}
T.load("ProjectHoomans", "server", "PNC/Production/HomeDutyService/PNC_HomeDutyService_Commands.lua")

local followerRec = {
    id = "npc_follow_2",
    alive = true,
    x = 12, y = 12, z = 0,
    runtime = {},
}
PNC.OrderSystem.SetOrder(followerRec, { kind = "follow", ownerUsername = "Psychopatz" })
T.equal(followerRec.standingOrder.kind, "follow", "initially standingOrder is follow")
T.equal(followerRec.runtime.followOrderActive, true, "followOrderActive is true while following")

local sentOk, sentState = PNC.HomeDutyService.SendHome(followerRec, "base-1", "player_requested", { allowFollowOverride = true })
T.equal(sentOk, true, "SendHome succeeds with allowFollowOverride")
T.equal(sentState, "RETURNING_HOME", "SendHome returns RETURNING_HOME")
T.equal(followerRec.orderSpec.kind, "travel", "orderSpec switches to travel")
T.equal(followerRec.standingOrder.kind, "colony_home", "standingOrder switches from follow to colony_home")
T.equal(followerRec.runtime.followOrderActive, nil, "followOrderActive cleared on SendHome")
T.equal(clearedIntents["npc_follow_2"], "return_home_command", "SendHome clears active WorldItemService intent")

-- Even if a work/task teardown calls RestoreStandingOrder, it must NOT revert to follow!
PNC.OrderSystem.RestoreStandingOrder(followerRec)
T.equal(followerRec.orderSpec.kind, "colony_home", "RestoreStandingOrder restores colony_home, NEVER follow")

-- 3. PersistenceCoordinator.Pump flushes dirty CoreStore ONLY when explicit coreActors domain is marked
local coreStoreSaves = 0
PsychopatzCore.Actors.RuntimeStore.Save = function()
    coreStoreSaves = coreStoreSaves + 1
    return true
end
PNC.PlayerCharacters = { Registry = { revision = 1, byUUID = {} } }
PNC.PlayerCharacterTypes = { NormalizeRegistry = function(r) return r end }
local Coordinator = T.load("ProjectHoomans", "server", "PNC/Server/PNC_PersistenceCoordinator.lua")
-- Routine pump without coreActors domain mark must NOT rewrite RuntimeStore
PNC.Registry.CoreStoreDirty = true
Coordinator.Pump(now + 10000, { force = true })
T.equal(coreStoreSaves, 0, "routine Pump without coreActors mark does not rewrite RuntimeStore")
-- Explicit order transition marks coreActors -> dedicated server Pump flushes dirty CoreStore
Coordinator.MarkDomainDirty("coreActors", "return_home_command")
local pumped, pumpStatus = Coordinator.Pump(now + 15000, { force = true })
T.equal(pumped, true, "Coordinator.Pump runs when coreActors is marked: " .. tostring(pumpStatus))
T.equal(coreStoreSaves, 1, "dedicated server Coordinator.Pump flushes CoreStore after explicit order transition")
T.equal(PNC.Registry.CoreStoreDirty, false, "CoreStoreDirty cleared after flush")

-- 4. WorldItemService blocks corpse-rip during travel + TickOwnership yields for active world_item
PNC.WorldItemContext = {
    Claims = { Claim = function() return true end, Release = function() end, ReleaseForNPC = function() end },
    FindBestCandidate = function() error("must not scan while traveling") end,
}
PNC.WorldItemCategories = {}
PNC.CorpseDumpLoot = { RequestAction = function() error("must not scan corpse dump while traveling") end }
PNC.WorldItemService = {}
T.load("ProjectHoomans", "server", "PNC/WorldItems/PNC_WorldItemService_Requests.lua")
-- Reload only WorldItemService (skip CorseDumpLoot require overwrite)
package.loaded["PNC/WorldItems/PNC_WorldItemService_Requests"] = PNC.WorldItemService
package.loaded["PNC/WorldItems/PNC_CorpseDumpLootService"] = PNC.CorpseDumpLoot
T.load("ProjectHoomans", "server", "PNC/WorldItems/PNC_WorldItemService.lua")

local travelingBleeding = {
    id = "npc_travel_bleed",
    alive = true,
    recruited = true,
    presenceState = "live",
    orderSpec = { kind = "travel", journeyId = "journey_home_42" },
    travel = returningRec.travel,
    inventory = { items = {} },
    runtime = {},
}
local ripOk, ripReason = PNC.WorldItemService.RequestBandageRip(travelingBleeding, { urgent = true })
T.equal(ripOk, false, "RequestBandageRip refuses while returning home")
T.equal(ripReason, "traveling", "RequestBandageRip reports traveling")

local autoOk, autoReason = PNC.WorldItemService.TickAutonomous(travelingBleeding, now + 20000)
T.equal(autoOk, false, "TickAutonomous refuses while returning home")
T.equal(autoReason, "traveling", "TickAutonomous reports traveling")

-- TickOwnership yields while world_item lease owns the actor at home (no AtHome tug-of-war)
local activeLease = { leaseId = "lease-wi-1", npcId = "npc_home_rip", sourceDomain = "world_item" }
PNC.TaskLeaseService = {
    ForNPC = function(id) return id == "npc_home_rip" and activeLease or nil end,
}
PNC.BehaviorSystem = {
    Internal = {
        TickOwnership = {
            choreographyOwnsBehavior = function() return false end,
        },
    },
}
T.load("ProjectHoomans", "shared", "PNC/Core/Behaviors/PNC_BehaviorSystem_Tick_Ownership.lua")

local homeRipRec = {
    id = "npc_home_rip",
    alive = true,
    orderSpec = { kind = "colony_home", baseId = "base-1" },
    runtime = {
        worldItem = { action = "rip_bandage", purpose = "wounded_no_bandage", phase = "TRAVEL" },
    },
}
local owned = PNC.BehaviorSystem.Internal.TickOwnership.Run(homeRipRec, {}, now)
T.equal(owned, true, "TickOwnership yields to active world_item lease so AtHome cannot halt movement")
T.equal(homeRipRec.activeBehavior, "RipClothing", "TickOwnership preserves RipClothing activeBehavior")

-- ActivityStatus prioritizes world_item (78) above work_and_home/at_home (70)
PNC.WorkService = {
    BuildActionInformation = function() return { kind = "at_home", baseId = "base-1" } end,
}
local ActivityStatus = T.load("ProjectHoomans", "shared", "PNC/Core/Activities/PNC_ActivityStatus.lua")
local status = ActivityStatus.Build(homeRipRec)
T.truthy(type(status) == "table", "ActivityStatus builds status for active world_item")
T.equal(status.activityId, "world_item:rip_bandage", "world_item status takes priority over at_home Idle")

-- Stale runtime.worldItem without lease/intent is cleaned automatically
activeLease = nil
local ownedStale = PNC.BehaviorSystem.Internal.TickOwnership.Run(homeRipRec, {}, now)
T.equal(ownedStale, false, "TickOwnership does not yield for stale worldItem without lease/intent")
T.equal(homeRipRec.runtime.worldItem, nil, "stale runtime.worldItem is cleared")

-- 5. Travel watchdog does not stall-fail an NPC actively self-bandaging en route home
PNC.Travel.Service = { Internal = {} }
T.load("ProjectHoomans", "shared", "PNC/Core/Travel/PNC_Travel_Service/PNC_Travel_Service_Core.lua")
local bandagingTraveler = {
    id = "npc_bandaging_home",
    alive = true,
    presenceState = "live",
    orderSpec = { kind = "travel", journeyId = "journey_home_42" },
    travel = deepCopy(returningRec.travel),
    runtime = {
        selfTreatment = { phase = "bandaging", partId = "ForeArm_L" },
    },
}
bandagingTraveler.travel.liveLastProgressAt = now - 60000
PNC.Registry.Data = { npc_bandaging_home = bandagingTraveler }
local escalated = PNC.Travel.Service.AuditActiveLiveJourneys(now, true)
T.equal(escalated, 0, "AuditActiveLiveJourneys does not stall-escalate while SelfBandage is active")
T.equal(bandagingTraveler.travel.liveLastProgressAt, now, "AuditActiveLiveJourneys refreshes liveLastProgressAt during SelfBandage")

T.finish("pnc_go_home_reload_and_world_item_race_smoke")
