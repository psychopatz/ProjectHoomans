local T = require "tests/support/test"
T.addPackagePaths()
isClient = function() return false end
isServer = function() return true end

local nowMs, worldHour, nextID = 10000, 10, 0
getGameTime = function() return { getWorldAgeHours = function() return worldHour end } end

local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
local SWTraversal = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldTraversal"
local SW = require "PsychopatzCore/SurvivorWorld/PsychopatzSurvivorWorld"

-- 1. Core ProjectMemberPosition prefers actorWorld.location when ACTIVE/paused & revision > 0
local grpAct = { id = "g:1", state = "ACTIVE", location = { x = 100, y = 100, z = 0 }, memberActorIDs = { "a1" } }
local p1, s1 = SWTraversal.ProjectMemberPosition(grpAct, "a1", { location = { revision = 1, position = { x = 42, y = 112, z = 0 } } }, worldHour)
T.equal(s1, "actor_position", "ACTIVE uses revised actor position")
T.near(p1.x, 42, 0.01, "actor_position x")
local p0, s0 = SWTraversal.ProjectMemberPosition(grpAct, "a1", { location = { revision = 0, position = { x = 42, y = 112, z = 0 } } }, worldHour)
T.equal(s0, "group", "unrevised uses group")
local jArr = assert(SWTraversal.GroupJourney.New("g:2", { origin = { x = 500, y = 500, z = 0 }, destination = { x = 500, y = 500, z = 0 }, startAt = 1, directRoute = true }, 1))
local grpArr = { id = "g:2", state = "ARRIVED", location = { x = 500, y = 500, z = 0 }, journey = jArr, memberActorIDs = { "a1" } }
local pA, sA = SWTraversal.ProjectMemberPosition(grpArr, "a1", { location = { revision = 1, position = { x = 42, y = 112, z = 0 } } }, worldHour)
T.equal(sA, "group", "arrived uses group")
T.near(pA.x, 500, 0.01, "arrived x")

-- Shared PNC fixture
local SHARED = T.path("ProjectHoomans", "shared", "PNC/Core/")
local SERVER = T.path("ProjectHoomans", "server", "PNC/")
local records, simGroups = {}, {}
local function dc(v) if type(v) ~= "table" then return v end; local o = {}; for k, x in pairs(v) do o[k] = dc(x) end; return o end
PNC = {
    Core = { Now = function() return nowMs end, IsAuthority = function() return true end, DeepCopy = dc, GenerateID = function(p) nextID = nextID + 1; return tostring(p or "id") .. ":" .. tostring(nextID) end },
    Const = { PRESENCE_LIVE = "live", PRESENCE_ABSTRACT = "abstract", ORDER_FOLLOW = "follow", ORDER_TRAVEL = "travel" },
    DirectorConfig = { RECENT_THREAT_HISTORY_LIMIT = 8, MISSIONS = { IDLE = true }, STATES = { IDLE = true, ARRIVED = true, TRAVELING = true, ACTIVE = true } },
    HoomansWorldView = { WorldAgeHours = function() return worldHour end, Emit = function() end, Touch = function() end },
    AbstractWorldTypes = {},
    AbstractLocations = { Get = function() return nil end, Depart = function() return true end, Arrive = function() return nil, "arrived" end },
    Registry = { Data = records, Get = function(id) return records[tostring(id)] end, GetLiveZombie = function() return nil end, MarkDirty = function() end },
    CoreSurvivorWorldAdapter = { CommitGroup = function(g) return g end },
    AbstractGroups = {
        Get = function(id) return simGroups[tostring(id)] end,
        List = function() local out = {}; for _, g in pairs(simGroups) do out[#out + 1] = g end; return out end,
        FindByMember = function(id) for _, g in pairs(simGroups) do for _, m in ipairs(g.memberIds or {}) do if m == id then return g end end end end,
        SetState = function(g, st, at, e) g.state, g.stateStartedAt, g.stateEndsAt = st, at, e or at; return true end,
    },
    AbstractGroupManagerInternal = { Authority = function() return true end, Touch = function() end },
    Network = { QueueRosterDelta = function() end, BroadcastRecord = function() end },
    SpatialIndex = { UpdateNPC = function() end },
    Scheduler = { SLOT_MS = 50, Schedule = function() end },
    SimulationClock = { Wake = function() end },
    OrderSystem = { Normalizers = { travel = true }, SetOrder = function(r, o) r.orderSpec = o end },
}

T.load(SHARED .. "Director/PNC_CoreGroupTraversalBridge.lua")
T.load(SHARED .. "Travel/PNC_Travel.lua")
T.load(SERVER .. "Director/AbstractGroupManager/PNC_AbstractGroupManager_State.lua")
T.load(SERVER .. "Director/AbstractGroupManager/PNC_AbstractGroupManager_ThreatAndLOD.lua")
local Bridge, Service, Convoys = PNC.CoreGroupTraversalBridge, PNC.Travel.Service, PNC.Travel.Convoys

-- 2. pausedForLive: SyncMemberLivePosition, 2nd member handoff, & RefreshLOD unpause
local pg = {
    id = "g:pause", factionID = "f1", state = "TRAVELING", simulation = { lod = "ACTIVE" },
    location = { id = "l1", x = 0, y = 0, z = 0 }, targetLocation = { id = "l2", x = 300, y = 0, z = 0 },
    memberIds = { "m1", "m2" }, memberActorIDs = { "m1", "m2" },
}
simGroups[pg.id] = pg
assert(Bridge.Begin(pg, { id = "l2", x = 300, y = 0, z = 0 }, 10, 10))
pg.journey.state, pg.journey.pausedForLive = "paused", true
local wps = Bridge.ExtractRemainingWaypoints(pg, 10, 0, 0)
T.truthy(wps and #wps >= 1, "waypoints extracted while paused")
records["m1"] = { id = "m1", alive = true, x = 150, y = 0, z = 0, presenceState = "abstract", runtime = {} }
records["m2"] = { id = "m2", alive = true, x = 20, y = 0, z = 0, presenceState = "live", runtime = {} }
PNC.Registry.GetLiveZombie = function(id) return id == "m2" and { getX = function() return 20 end, getY = function() return 0 end, getZ = function() return 0 end } or nil end
Service.OnMaterialized(records["m2"])
T.truthy(records["m2"].travel and records["m2"].travel.ephemeralGroupHandoff, "2nd member handoff while paused")
T.equal(Bridge.SyncMemberLivePosition(pg, 180, 90, 0, 11), true, "paused sync")
T.equal(pg.journey.state, "paused", "stays paused with live member")
PNC.Registry.GetLiveZombie = function() return nil end
records["m2"].presenceState = "abstract"
PNC.AbstractGroups.RefreshLOD(pg, 12)
T.equal(pg.state, "TRAVELING", "stays TRAVELING")
T.equal(pg.journey.state, "en_route", "unpaused to en_route")
T.equal(pg.journey.pausedForLive, nil, "cleared pausedForLive")

-- 3. SynchronizeMembersAtLocation skips active travel & rangeExitReenterAt
records["tAct"] = { id = "tAct", alive = true, x = 42, y = 110, z = 0, presenceState = "abstract", travel = { state = "en_route" } }
records["tCool"] = { id = "tCool", alive = true, x = 44, y = 110, z = 0, presenceState = "abstract", runtime = { rangeExitReenterAt = nowMs + 2000 } }
records["tIdle"] = { id = "tIdle", alive = true, x = 45, y = 110, z = 0, presenceState = "abstract", runtime = {} }
PNC.AbstractGroups.SynchronizeMembersAtLocation({ location = { x = 100, y = 100, z = 0 }, memberIds = { "tAct", "tCool", "tIdle" } })
T.equal(records["tAct"].x, 42, "skips traveler")
T.equal(records["tCool"].x, 44, "skips cooldown")
T.truthy(math.abs(records["tIdle"].x - 100) <= 2, "syncs idle")

-- 4. Convoy AdvanceAbstractConvoy mirrors journey.x/y/z
Convoys.Reset()
local cm = { id = "cm", alive = true, x = 100, y = 100, z = 0, presenceState = "abstract", runtime = {} }
records[cm.id] = cm
assert(Service.Start(cm, { x = 400, y = 100, z = 0 }, { directRoute = true }))
worldHour = worldHour + 0.1
Convoys.AdvanceAbstractConvoy(Convoys.GetForNPC(cm.id), worldHour, Service)
T.near(cm.travel.x, cm.x, 0.01, "convoy journey.x")
T.near(cm.travel.y, cm.y, 0.01, "convoy journey.y")

-- 5. CoreProvider bumps revision & preserves promoted coordinates
local actorReg = Actors.NewRegistry()
local worldReg = assert(SW.NewRegistry({ worldSeed = 777 }))
local fac = assert(worldReg:UpsertFaction({ id = "f1", name = "F1", archetypeID = "neutral" }))
local comm = assert(worldReg:UpsertCommunity({ id = "c1", factionID = fac.id, name = "Enclave", status = "active", home = { x = 100, y = 100, z = 0 } }))
assert(actorReg:Create({
    actorId = "away1", identitySeed = "s1", world = { position = { x = 100, y = 100, z = 0 } },
    providerLease = { provider = "PsychopatzCore", owner = "fix", state = "abstract", acquiredAt = 0 },
    extensions = { ["PsychopatzCore.SurvivorWorld"] = { factionID = fac.id, groupID = "g:vis", role = "member" } },
}))
records["away1"] = { id = "away1", coreActorID = "away1", alive = true, x = 42, y = 112, z = 0, presenceState = "abstract", runtime = {} }
local visGrp = { id = "g:vis", factionID = fac.id, homeCommunityID = comm.id, groupType = "SCAVENGER", state = "ACTIVE", location = { x = 100, y = 100, z = 0 }, memberIds = { "away1" }, memberActorIDs = { "away1" } }
simGroups = { [visGrp.id] = visGrp }
assert(worldReg:UpsertGroup(visGrp))
PsychopatzCore = { RuntimeRole = { AllowsServerCode = function() return true end }, Actors = { DefaultRegistry = actorReg }, SurvivorWorld = SW }
SW.GetRuntimeRegistry = function() return worldReg end
T.load(SHARED .. "Persistence/PNC_Persistence_CoreProvider.lua")
T.equal(PNC.Persistence.CoreProvider.SyncPresenceLease(records["away1"], nil, PsychopatzCore), true, "lease sync")
local sa = actorReg:Get("away1")
T.truthy((sa.world.location.revision or 0) >= 1, "revision bumped")
T.near(sa.world.location.position.x, 42, 0.01, "core pos synced")
PNC.Persistence.CoreProvider.QueryPromotionCandidates({ { getX = function() return 90 end, getY = function() return 90 end } }, 80, nowMs, PsychopatzCore)
T.near(records["away1"].x, 42, 0.01, "promotion scan preserves away1.x")
T.finish("pnc_abstract_position_edge_cases_smoke")
