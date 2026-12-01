local T = require "tests/support/test"
T.addPackagePaths()
isClient = function() return false end
isServer = function() return true end

local worldHour, nextID = 10, 0
getGameTime = function() return { getWorldAgeHours = function() return worldHour end } end
PsychopatzCore = { RuntimeRole = { AllowsServerCode = function() return true end } }

local SHARED = T.path("ProjectHoomans", "shared", "PNC/Core/")
local SERVER = T.path("ProjectHoomans", "server", "PNC/")
local records, commits = {}, 0
local baseLoc = { id = "loc:enclave", type = "SETTLEMENT", name = "Enclave", x = 100, y = 100, z = 0 }

PNC = {
    Core = {
        Now = function() return 1000 end,
        IsAuthority = function() return true end,
        GenerateID = function(p) nextID = nextID + 1; return tostring(p or "id") .. ":" .. tostring(nextID) end,
    },
    Const = { PRESENCE_LIVE = "live", PRESENCE_ABSTRACT = "abstract", ORDER_FOLLOW = "follow" },
    DirectorConfig = {
        RECENT_THREAT_HISTORY_LIMIT = 8,
        MISSIONS = { IDLE = true },
        STATES = { IDLE = true, ARRIVED = true, TRAVELING = true, ACTIVE = true },
    },
    HoomansWorldView = { WorldAgeHours = function() return worldHour end, Emit = function() end, Touch = function() end },
    AbstractWorldTypes = {},
    AbstractLocations = {
        Get = function(id) return id == baseLoc.id and baseLoc or nil end,
        Depart = function() return true end,
        Arrive = function() return baseLoc, "arrived" end,
    },
    Registry = {
        Get = function(id) return records[tostring(id)] end,
        GetLiveZombie = function() return nil end,
        MarkDirty = function() end,
    },
    CoreSurvivorWorldAdapter = { CommitGroup = function(g) commits = commits + 1; return g end },
    AbstractGroups = {
        Get = function() return nil end,
        SetState = function(g, st, at, e) g.state, g.stateStartedAt, g.stateEndsAt = st, at, e or at; return true, "changed" end,
    },
    AbstractGroupManagerInternal = { Authority = function() return true end, Touch = function() end },
    Network = { QueueRosterDelta = function() end, BroadcastRecord = function() end },
    SpatialIndex = { UpdateNPC = function() end },
    Scheduler = { SLOT_MS = 50, Schedule = function() end },
    SimulationClock = { Wake = function() end },
}

T.load(SHARED .. "Director/PNC_CoreGroupTraversalBridge.lua")
T.load(SERVER .. "Director/AbstractGroupManager/PNC_AbstractGroupManager_ThreatAndLOD.lua")
local Bridge = PNC.CoreGroupTraversalBridge

-- 1. RefreshLOD & Bridge.Begin preserve centroid away from enclave
records["n1"] = { id = "n1", alive = true, x = 40, y = 110, z = 0, presenceState = "abstract" }
records["n2"] = { id = "n2", alive = true, x = 42, y = 110, z = 0, presenceState = "abstract" }
local vis = {
    id = "g:vis", state = "ACTIVE", simulation = { lod = "ACTIVE" },
    location = { id = baseLoc.id, type = "SETTLEMENT", name = "Enclave", x = 100, y = 100, z = 0 },
    memberIds = { "n1", "n2" },
}
PNC.AbstractGroups.RefreshLOD(vis, 10)
T.equal(vis.state, "ARRIVED", "arrived")
T.near(vis.location.x, 41, 0.01, "loc x")
T.near(vis.location.y, 110, 0.01, "loc y")
T.equal(baseLoc.x, 100, "baseLoc immutable")
local dj = assert(Bridge.Begin(vis, { id = "loc:d", x = 500, y = 110, z = 0 }, 5, 10))
T.near(dj.origin.x, 41, 0.01, "origin x")

-- 2. Directed TRAVELING group stays TRAVELING across RefreshLOD
local dirG = {
    id = "g:dir", state = "TRAVELING", simulation = { lod = "ACTIVE" },
    location = { id = baseLoc.id, x = 100, y = 100, z = 0 },
    journey = { id = "j1", state = "en_route", x = 40, y = 110, z = 0 }, memberIds = { "n1" },
}
PNC.AbstractGroups.RefreshLOD(dirG, 10.5)
T.equal(dirG.state, "TRAVELING", "directed stays TRAVELING")

-- 3. Bridge.SyncMemberLivePosition forward sync, trailing guard, & rebase
local bg = { id = "g:b", location = { id = baseLoc.id, x = 0, y = 0, z = 0 }, memberIds = { "n1" } }
assert(Bridge.Begin(bg, { id = "loc:e", x = 300, y = 0, z = 0 }, 10, 10))
bg.journey.route.points = { { x = 0, y = 0, z = 0 }, { x = 150, y = 0, z = 0 }, { x = 300, y = 0, z = 0 } }
bg.journey.route.cumulative = { 0, 150, 300 }
bg.journey.distanceTotal = 300

local prevC = commits
T.equal(Bridge.SyncMemberLivePosition(bg, 200, 2, 0, 12), true, "forward sync")
T.equal(bg.journey.segmentIndex, 2, "segmentIndex=2")
T.equal(commits, prevC + 1, "committed")
local okB, rB = Bridge.SyncMemberLivePosition(bg, 20, 0, 0, 12)
T.equal(okB, false, "trailing rejected")
T.equal(rB, "not_advanced", "not_advanced")
local okR, rR = Bridge.SyncMemberLivePosition(bg, 200, 140, 0, 12.5)
T.equal(okR, true, rR)
T.near(bg.journey.x, 200, 0.01, "rebase x")
T.near(bg.journey.y, 140, 0.01, "rebase y")
T.equal(#bg.journey.route.points, 2, "2-point rebase")

-- 4. Convoys.SyncLivePosition + OnAbstracted + detour rebase
T.load(SHARED .. "Base/PNC_Constants.lua")
T.load(SHARED .. "Travel/PNC_Travel.lua")
local Service, Convoys = PNC.Travel.Service, PNC.Travel.Convoys
Convoys.Reset()
local cA = { id = "cA", alive = true, x = 100, y = 100, z = 0, presenceState = "live", runtime = {} }
local cB = { id = "cB", alive = true, x = 101, y = 100, z = 0, presenceState = "live", runtime = {} }
records[cA.id], records[cB.id] = cA, cB
assert(Service.Start(cA, { x = 600, y = 100, z = 0 }, { directRoute = true }))
assert(Service.Start(cB, { x = 600, y = 100, z = 0 }, { directRoute = true }))
cA.presenceState = "abstract"
Service.OnAbstracted(cA, { getX = function() return 320 end, getY = function() return 104 end, getZ = function() return 0 end })
local convoy = Convoys.GetForNPC(cA.id)
T.near(convoy.distanceTravelled, 220, 1.0, "convoy forward")
worldHour = worldHour + 0.01
Convoys.AdvanceAbstractConvoy(convoy, worldHour, Service)
T.truthy(cA.x >= 318, "convoy preserved x")

local solo = { id = "solo", alive = true, x = 100, y = 100, z = 0, presenceState = "live", runtime = {} }
records[solo.id] = solo
assert(Service.Start(solo, { x = 600, y = 100, z = 0 }, { directRoute = true }))
solo.presenceState = "abstract"
Service.OnAbstracted(solo, { getX = function() return 40 end, getY = function() return 130 end, getZ = function() return 0 end })
T.equal(solo.travel.convoyId, nil, "detached")
T.near(solo.travel.origin.x, 40, 0.01, "solo origin x")
worldHour = worldHour + 0.05
Service.Advance(solo, worldHour)
T.truthy(solo.x >= 40 and solo.x < 100, "advances east")

-- 5. PresentationAdapter preserves displaced abstract positions
local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
local World = require "PsychopatzCore/SurvivorWorld/PsychopatzSurvivorWorld"
local world = assert(World.NewRegistry({ worldSeed = 4242 }))
local actorReg = Actors.NewRegistry()
local fac = assert(world:UpsertFaction({ id = "fac:p", name = "P", archetypeID = "neutral" }))
local comm = assert(world:UpsertCommunity({ id = "com:p", factionID = fac.id, name = "Enclave", status = "active", home = { x = 100, y = 100, z = 0 } }))
local mixed = {
    id = "g:mix", factionID = fac.id, homeCommunityID = comm.id, groupType = "SCAVENGER",
    state = "ACTIVE", location = { x = 100, y = 100, z = 0 },
    memberIds = { "aAway", "aHome" }, memberActorIDs = { "aAway", "aHome" },
}
PNC.AbstractGroups.Get = function(id) return id == mixed.id and mixed or nil end
records["aAway"] = { id = "aAway", alive = true, x = 42, y = 112, z = 0, abstractGroupId = mixed.id }
records["aHome"] = { id = "aHome", alive = true, x = 100, y = 100, z = 0, abstractGroupId = mixed.id }
local lease = { provider = "PsychopatzCore", owner = "fixture:p", state = "abstract", acquiredAt = 0 }
local aAway = assert(actorReg:Create({ actorId = "aAway", identitySeed = "a1", world = { position = { x = 42, y = 112, z = 0 } }, providerLease = lease, extensions = { ["PsychopatzCore.SurvivorWorld"] = { factionID = fac.id, groupID = mixed.id, role = "member" } } }))
local aHome = assert(actorReg:Create({ actorId = "aHome", identitySeed = "a2", world = { position = { x = 100, y = 100, z = 0 } }, providerLease = lease, extensions = { ["PsychopatzCore.SurvivorWorld"] = { factionID = fac.id, groupID = mixed.id, role = "member" } } }))
assert(world:UpsertGroup(mixed))
T.load(SERVER .. "Director/PNC_CoreSurvivorWorldPresentationAdapter.lua")

local eAway = assert(World.Presentation.BuildActorEntry(world, actorReg:Get(aAway.actorId), mixed, worldHour))
T.near(eAway.position.x, 42, 0.01, "away x")
T.near(eAway.position.y, 112, 0.01, "away y")
local eHome = assert(World.Presentation.BuildActorEntry(world, actorReg:Get(aHome.actorId), mixed, worldHour))
T.equal(eHome.positionSource, "group", "home group source")
T.finish("pnc_abstract_position_preservation_smoke")
