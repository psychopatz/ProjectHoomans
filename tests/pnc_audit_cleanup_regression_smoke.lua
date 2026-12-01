local T = require "tests/support/test"
T.addPackagePaths()
isClient = function() return false end
isServer = function() return true end

local nowMs, worldHour, nextID = 1000, 10, 0
getGameTime = function() return { getWorldAgeHours = function() return worldHour end } end
getTimestampMs = function() return nowMs end

require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldHazards"
local CG = require "PsychopatzCore/World/SurvivorWorld/Traversal/PsychopatzSurvivorWorldCorridorGraph"
local Coord = require "PsychopatzCore/Travel/PsychopatzGroupCorridorCoordinator"

-- 1. Build 42 IsoMetaChunk hazard calibration + Tier 3 Water exclusion
local mockInt, hasUnadj = 6.03, true
getWorld = function()
    return {
        getMetaGrid = function()
            return {
                getChunkDataFromTile = function()
                    return {
                        getZombieIntensity = function() return mockInt end,
                        getUnadjustedZombieIntensity = hasUnadj and function() return 128 end or nil,
                    }
                end,
                getZonesIntersecting = function(_, minX, minY)
                    if minX == 0 and minY == 0 then
                        return {
                            size = function() return 1 end,
                            get = function()
                                return {
                                    getType = function() return "Water" end,
                                    getX = function() return 0 end, getY = function() return 0 end,
                                    getWidth = function() return 256 end, getHeight = function() return 256 end,
                                }
                            end,
                        }
                    end
                    return { size = function() return 0 end }
                end,
                getCellData = function() return nil end,
            }
        end,
    }
end

T.near(CG.EvaluateZombieHazardMultiplier(10, 10), 1.65, 0.02, "B42 6.03 -> ~1.65x")
mockInt = 0.06
T.near(CG.EvaluateZombieHazardMultiplier(10, 10), 1.00, 0.01, "B42 0.06 -> 1.0x")
hasUnadj, mockInt = false, 128
T.near(CG.EvaluateZombieHazardMultiplier(10, 10), 1.65, 0.01, "legacy 128 -> 1.65x")

CG.Reset()
local waterSec = CG.EnsureSector(0, 0)
local wildInWater = 0
for i = 1, #waterSec.nodes do if waterSec.nodes[i].kind == "wilderness" then wildInWater = wildInWater + 1 end end
T.equal(wildInWater, 0, "Tier 3 excludes full-water sector")

-- 2. Empty group eviction in Coordinator
Coord.Reset()
local eg = Coord.GetOrCreate("evict:1", { points = { { x = 0, y = 0, z = 0 }, { x = 200, y = 0, z = 0 } } })
Coord.RegisterMember(eg, "a1", 0, 0, 0, "active", nowMs)
T.truthy(Coord.Get("evict:1"), "group present while populated")
Coord.RemoveMember(eg, "a1")
T.equal(Coord.Get("evict:1"), nil, "empty group evicted")

-- Shared PNC fixture
local SHARED = T.path("ProjectHoomans", "shared", "PNC/Core/")
local stamps, records = {}, {}
CG.StampBlockedArea = function(x, y, r) stamps[#stamps + 1] = { x = x, y = y, r = r } end
PsychopatzCore = { SurvivorWorld = { CorridorGraph = CG }, Travel = { GroupCorridorCoordinator = Coord } }
local function dc(v) if type(v) ~= "table" then return v end; local o = {}; for k, x in pairs(v) do o[k] = dc(x) end; return o end
PNC = {
    Core = { Now = function() return nowMs end, IsAuthority = function() return true end, DeepCopy = dc, GenerateID = function(p) nextID = nextID + 1; return tostring(p or "id") .. ":" .. tostring(nextID) end },
    Registry = { Get = function(id) return records[tostring(id)] end, GetLiveZombie = function() return nil end, MarkDirty = function() end },
    OrderSystem = { Normalizers = { travel = true }, SetOrder = function(r, o) r.orderSpec = o end },
    NavigationRouter = { ActivateFallback = function() return false end },
    PathService = {}, Network = { QueueRosterDelta = function() end, BroadcastRecord = function() end },
    SpatialIndex = { UpdateNPC = function() end }, Scheduler = { SLOT_MS = 50, Schedule = function() end }, SimulationClock = { Wake = function() end },
}
T.load(SHARED .. "Base/PNC_Constants.lua")
PNC.Const.TRAVEL_LIVE_PROGRESS_TIMEOUT_MS, PNC.Const.TRAVEL_LIVE_RECOVERY_COOLDOWN_MS = 1000, 1000
T.load(SHARED .. "Pathing/PNC_GroupNavigationService.lua")
T.load(SHARED .. "Pathing/PNC_LoadedPortalProjector.lua")
T.load(SHARED .. "Pathing/PNC_EnginePathPlanner.lua")
T.load(SHARED .. "Travel/PNC_Travel.lua")

local GroupNav, Projector, Planner, Service = PNC.GroupNavigationService, PNC.LoadedPortalProjector, PNC.EnginePathPlanner, PNC.Travel.Service
Planner.Internal.EnsureNavigation = function(r) r.runtime = r.runtime or {}; r.runtime.localNavigation = r.runtime.localNavigation or {}; return r.runtime.localNavigation end
Planner.CanUseNativePath = function() return true end
Planner.Internal.BeginRequest = function() end
Planner.Internal.RouteNeed = function() return true, "need" end

-- 3. Stagger resets on planRevision change
GroupNav.Reset()
local recA = { id = "gA", factionID = "fZ", x = 0, y = 0, z = 0, runtime = {}, orderSpec = { kind = "travel" } }
local recB = { id = "gB", factionID = "fZ", x = 1, y = 0, z = 0, runtime = {}, orderSpec = { kind = "travel" } }
local g1 = GroupNav.SyncMember(recA, nil, { x = 200, y = 0, z = 0 }, nowMs)
GroupNav.SyncMember(recB, nil, { x = 200, y = 0, z = 0 }, nowMs)
T.equal(GroupNav.CanSubmitNativePath(recB, nowMs), false, "waits rev 1")
T.equal(GroupNav.CanSubmitNativePath(recB, nowMs + 120), true, "allowed rev 1")
g1.planRevision = g1.planRevision + 1
T.equal(GroupNav.CanSubmitNativePath(recB, nowMs + 120), false, "stagger resets")
T.equal(GroupNav.CanSubmitNativePath(recB, nowMs + 240), true, "allowed after reset")

-- 4. StampBlockedArea + indoor_entry_* + groupRejoinRoute
T.equal(Projector.ShouldBlockWallGrindFallback(recA, nil, { activeSubGoalKind = "indoor_entry_door" }, nil), true, "blocks indoor_entry_door")
T.equal(Projector.ShouldBlockWallGrindFallback(recA, nil, { activeSubGoalKind = "indoor_entry_window" }, nil), true, "blocks indoor_entry_window")
for i = 1, #Projector.Internal.PROBE_RADIANS do Projector.MarkPortalFailed(recA, 50, 60, 0, nowMs + i) end
T.equal(#stamps, 1, "MarkPortalFailed stamps after full probe sweep")

getCell = function() return { getGridSquare = function(_, gx, gy) return (gx >= 0 and gx <= 60 and gy >= -30 and gy <= 30) and {} or nil end } end
local rBody = { getX = function() return 10 end, getY = function() return 0 end, getZ = function() return 0 end }
local rRec = { id = "rj1", x = 10, y = 0, z = 0, runtime = { groupRejoinRoute = { points = { { x = 10, y = 0, z = 0 }, { x = 40, y = 20, z = 0 }, { x = 100, y = 20, z = 0 } } } } }
local portal = Projector.Resolve(rRec, rBody, { x = 100, y = 20, z = 0 }, nowMs)
T.truthy(portal and portal.y > 5, "LoadedPortalProjector follows groupRejoinRoute")

-- 5. queuedPassageHold clears native request, steers, & releases on grant
local cleared, grantedNext = 0, false
local holdRec = { id = "qh1", runtime = { pathing = { phase = "active" }, localNavigation = { upcomingPassage = { toX = 12, toY = 10, toZ = 0 } } } }
local holdBody = { getX = function() return 10 end, getY = function() return 10 end, getZ = function() return 0 end }
Planner.Internal.StageUpcomingPathPassage = function() return true end
Planner.Internal.ClearEngineRequest = function() cleared = cleared + 1 end
GroupNav.IsCollectiveAllowed = function() return true end
GroupNav.AcquirePassageSlot = function() if grantedNext then return true, nil end; return false, { x = 10.5, y = 10, z = 0 } end
local okQ, rQ = Planner.Internal.HandoffUpcomingPassage(holdRec, holdBody, holdRec.runtime.localNavigation)
T.equal(okQ, true, "queued yields")
T.equal(rQ, "passage_queued", "passage_queued")
T.equal(cleared, 1, "cleared request")
local steer = Planner.GetSteeringTarget(holdRec, holdBody, { x = 20, y = 10, z = 0 }, nil)
T.near(steer.x, 10.5, 0.01, "steers to holdTarget")
grantedNext, nowMs = true, nowMs + 300
Planner.Internal.RouteNeed = function() return false, "arrived" end
Planner.GetSteeringTarget(holdRec, holdBody, { x = 20, y = 10, z = 0 }, nil)
T.equal(holdRec.runtime.pathing.queuedPassageHold, nil, "releases hold on grant")

-- 6. recoverLiveStall triggers GroupNavigationService.ReportLocalStall
recB.presenceState = "live"
records[recB.id] = recB
assert(Service.Start(recB, { x = 200, y = 0, z = 0 }, { directRoute = true }))
local bBody = { getX = function() return 1 end, getY = function() return 0 end, getZ = function() return 0 end }
Service.CheckLiveProgress(recB, bBody, nowMs)
nowMs = nowMs + 2000
Service.CheckLiveProgress(recB, bBody, nowMs)
nowMs = nowMs + 2000
Service.CheckLiveProgress(recB, bBody, nowMs)
T.truthy(GroupNav.GetStats().stallsSplit >= 1, "recoverLiveStall splits via ReportLocalStall")
T.finish("pnc_audit_cleanup_regression_smoke")
