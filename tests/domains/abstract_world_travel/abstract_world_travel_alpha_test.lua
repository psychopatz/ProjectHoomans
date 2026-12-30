-- Consolidated ProjectHoomans domain test suite: abstract_world_travel/abstract_world_travel_alpha (18 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("abstract_world_travel.abstract_world_travel_alpha", function()
    T.test("abstract_hazard_and_midroute", function()
        -- uses shared kernel T
        T.load("tests/support/npc_foundation_fixture.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Base/PNC_Sandbox.lua")
        T.load("ProjectHoomans", "server", "PNC/Director/PNC_AbstractCombatProfile.lua")
        T.load("ProjectHoomans", "server", "PNC/Director/PNC_AbstractHazardResolver.lua")

        local function assertTrue(cond, label)
            if not cond then error((label or "assertTrue") .. " failed") end
        end

        local function assertEq(a, b, label)
            if a ~= b then error((label or "assertEq") .. ": expected " .. tostring(b) .. ", got " .. tostring(a)) end
        end

        local Hazard = PNC.AbstractHazardResolver
        assertTrue(type(Hazard.EvaluateThreatAt) == "function", "EvaluateThreatAt exists")
        assertTrue(type(Hazard.ApplyColonistLossPolicy) == "function", "ApplyColonistLossPolicy exists")

        -- Mock IsoMetaGrid with zombie intensity + nearby shelter building (real B42 void 5-arg signature).
        local prevGetWorld = _G.getWorld
        local prevArrayList = _G.ArrayList
        _G.ArrayList = {
            new = function()
                local items = {}
                return {
                    add = function(_, item) items[#items + 1] = item end,
                    size = function() return #items end,
                    get = function(_, idx) return items[idx + 1] end,
                }
            end,
        }
        _G.getWorld = function()
            return {
                getMetaGrid = function()
                    return {
                        getChunkData = function(_, cx, cy)
                            return {
                                getZombieIntensity = function()
                                    if cx == 125 and cy == 125 then return 120 end
                                    return 10
                                end,
                            }
                        end,
                        getBuildingsIntersecting = function(_, _x, _y, _w, _h, result)
                            result:add({
                                getX = function() return 1015 end,
                                getY = function() return 1012 end,
                                getW = function() return 8 end,
                                getH = function() return 6 end,
                            })
                        end,
                    }
                end,
            }
        end

        -- 1. MetaGrid zombie intensity + pluggable horde threat provider.
        local tBase = Hazard.EvaluateThreatAt(1005, 1005, 5.0)
        assertEq(tBase.metaIntensity, 120, "metaIntensity reads IsoMetaChunk")
        assertEq(tBase.totalThreat, 120, "totalThreat without provider")

        assertTrue(Hazard.RegisterThreatProvider("test_horde", function(x, y)
            if x >= 1000 and x <= 1050 then return 80 end
            return 0
        end), "threat provider registered")

        local tWithHorde = Hazard.EvaluateThreatAt(1005, 1005, 5.0)
        assertEq(tWithHorde.providerThreat, 80, "providerThreat added")
        assertEq(tWithHorde.totalThreat, 200, "totalThreat = meta + provider")
        Hazard.UnregisterThreatProvider("test_horde")

        -- 2. Colonist loss policy: 100% SOS shelters in nearby building with item loss.
        local prevSandbox = _G.SandboxVars
        _G.SandboxVars = {
            ProjectHoomans = {
                OffCameraColonistSOSChance = 100.0,
                OffCameraColonistSOSItemLossPercent = 50.0,
            },
        }

        local weakColonist = {
            id = "col_sos_1",
            name = "Alex Mercer",
            alive = true,
            recruited = true,
            x = 1005,
            y = 1005,
            z = 0,
            health = { current = 80, max = 100 },
            equipment = {},
            inventory = {
                { fullType = "Base.WaterBottleFull", count = 1 },
                { fullType = "Base.TinnedBeans", count = 1 },
                { fullType = "Base.Bandage", count = 1 },
                { fullType = "Base.Hammer", count = 1 },
            },
        }

        local resSOS = Hazard.ResolveForParticipants({ weakColonist }, 1005, 1005, 12.0, {
            entityId = "npc:col_sos_1",
            isPlayerColonist = true,
            threatOverride = { totalThreat = 220 },
        })
        assertEq(resSOS.outcome, "OVERWHELMED", "weak colonist overwhelmed by 220 threat")
        assertEq(resSOS.policyOutcome, "SOS", "100% SOS chance yields SOS")
        assertTrue(weakColonist.alive ~= false, "SOS colonist remains alive")
        assertTrue(type(weakColonist.sosState) == "table" and weakColonist.sosState.active == true, "sosState active")
        assertTrue(weakColonist.sosState.shelteredInBuilding == true, "sheltered inside MetaGrid building")
        assertEq(weakColonist.x, 1019, "moved to building center x")
        assertEq(weakColonist.y, 1015, "moved to building center y")

        -- 3. Colonist loss policy: 0% SOS yields permadeath.
        _G.SandboxVars.ProjectHoomans.OffCameraColonistSOSChance = 0.0
        local doomedColonist = {
            id = "col_dead_1",
            name = "Morgan Reed",
            alive = true,
            recruited = true,
            x = 1005,
            y = 1005,
            z = 0,
            health = { current = 80, max = 100 },
            equipment = {},
        }
        local resDead = Hazard.ResolveForParticipants({ doomedColonist }, 1005, 1005, 12.0, {
            entityId = "npc:col_dead_1",
            isPlayerColonist = true,
            threatOverride = { totalThreat = 220 },
        })
        assertEq(resDead.outcome, "OVERWHELMED", "doomed colonist overwhelmed")
        assertEq(resDead.policyOutcome, "DEAD", "0% SOS chance yields DEAD")
        assertEq(doomedColonist.alive, false, "doomed colonist marked alive=false")

        -- 4. Debug snapshot captures recent events.
        local snap = Hazard.GetDebugSnapshot()
        assertTrue(#snap.recentEvents >= 2, "recentEvents populated for debug map")

        _G.SandboxVars = prevSandbox
        _G.getWorld = prevGetWorld
        _G.ArrayList = prevArrayList
        print("PASS: pnc_abstract_hazard_and_midroute_smoke")
    end)

    T.test("abstract_mobile_accidents", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "server", "PNC/Director/")

        local groups = {
            { id = "refugees", factionId = "f_refugee", groupType = "REFUGEE",
                memberIds = { "r1", "r2" }, diagnostics = {} },
            { id = "player", factionId = "f_player", groupType = "LOOTER",
                memberIds = { "p1" }, diagnostics = {} },
            { id = "live", factionId = "f_live", groupType = "TRADER",
                memberIds = { "t1" }, diagnostics = {} },
        }
        local killed = {}
        local destroyed = {}
        PNC = {
            DirectorConfig = { MOBILE_ACCIDENT_INTERVAL_HOURS = 2 },
            Sandbox = { MobileGroupAccidentChance = function(kind)
                return kind == "REFUGEE" and 100 or 1
            end },
            AbstractScavengeResolver = { Hash = function() return 0 end },
            HoomansWorldView = {
                WorldAgeHours = function() return 2 end,
                Touch = function() end,
                Emit = function() end,
            },
            AbstractGroups = {
                List = function() return groups end,
                HasLiveMembers = function(group) return group.id == "live" end,
                Remove = function(id) destroyed[#destroyed + 1] = "group:" .. id end,
            },
            AbstractCasualtyResolver = {
                KillMembers = function(group, ids)
                    for _, id in ipairs(ids) do killed[#killed + 1] = id end
                    group.memberIds = {}
                    return ids
                end,
            },
            Factions = {
                IsPlayerFaction = function(id) return id == "f_player" end,
                Destroy = function(id) destroyed[#destroyed + 1] = "faction:" .. id end,
            },
            Registry = { Get = function(id) return { id = id, alive = true } end },
        }

        T.load(ROOT .. "PNC_AbstractMobileAccidents.lua")
        T.truthy(PNC.AbstractMobileAccidents.Process(2) == 1,
            "accident pass did not isolate eligible abstract AI groups")
        T.truthy(#killed == 2 and killed[1] == "r1" and killed[2] == "r2",
            "per-member accident rolls did not select the eligible members")
        T.truthy(destroyed[1] == "group:refugees"
            and destroyed[2] == "faction:f_refugee",
            "empty mobile group and faction were not retired")
        T.truthy(PNC.AbstractMobileAccidents.Process(2) == 0,
            "same two-hour bucket was processed more than once")
    end)

    T.test("abstract_position_edge_cases", function()
        -- uses shared kernel T
        T.addPackagePaths()
        isClient = function() return false end
        isServer = function() return true end

        local nowMs, worldHour, nextID = 10000, 10, 0
        getGameTime = function() return { getWorldAgeHours = function() return worldHour end } end

        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        local SWTraversal = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldTraversal"
        local SW = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorld"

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
    end)

    T.test("abstract_position_preservation", function()
        -- uses shared kernel T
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
        local World = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorld"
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
    end)

    T.test("abstract_world_foundation", function()
        -- uses shared kernel T
        local SHARED = T.path("ProjectHoomans", "shared", "PNC/Core/")
        local SERVER = T.path("ProjectHoomans", "server", "PNC/Director/")

        local worldHour = 100
        local modData = {}
        function isClient() return false end
        function isServer() return true end
        function getCell() return nil end
        function getGameTime()
            return { getWorldAgeHours = function() return worldHour end }
        end
        Events = { OnInitGlobalModData = { Add = function() end },
            OnSave = { Add = function() end } }
        ModData = { getOrCreate = function(key)
            modData[key] = modData[key] or {}
            return modData[key]
        end }

        PNC = {
            Core = {
                IsAuthority = function() return true end,
                DeepCopy = function(value)
                    if type(value) ~= "table" then return value end
                    local output = {}
                    for key, item in pairs(value) do
                        output[key] = PNC.Core.DeepCopy(item)
                    end
                    return output
                end,
                LogWarn = function() end,
            },
            Const = { PRESENCE_LIVE = "live" },
            Registry = { Data = {}, Dirty = {} },
            SpatialIndex = { QueryPlayers = function() return {} end,
                UpdateNPC = function() end },
        }
        function PNC.Registry.Get(id) return PNC.Registry.Data[id] end
        function PNC.Registry.GetLiveZombie(_id) return nil end
        function PNC.Registry.MarkDirty(record, reason)
            PNC.Registry.Dirty[record.id] = reason
        end

        T.load(SHARED .. "Director/PNC_DirectorConfig.lua")
        T.load(SHARED .. "Director/PNC_AbstractWorldTypes.lua")
        T.load(SHARED .. "Factions/PNC_FactionConstants.lua")
        T.load(SHARED .. "Scheduling/PNC_Scheduler.lua")

        local faction = { id = "faction_test", archetypeID = "looter",
            leaderNPCID = "npc_1", status = "active",
            memberIDs = { npc_1 = true, npc_2 = true },
            mobile = { active = true, site = { id = "site_origin", kind = "building",
                home = { x = 0, y = 0, z = 0, radius = 10 },
                bounds = { minX = -2, minY = -2, maxX = 2, maxY = 2,
                    minZ = 0, maxZ = 0 } } },
        }
        PNC.Factions = {
            Get = function(id) return id == faction.id and faction or nil end,
            List = function() return { faction } end,
            IsMobileGroup = function(value) return value and value.mobile
                and value.mobile.active == true end,
            EnsureLoaded = function() return true end,
        }
        PNC.Communities = { EnsureLoaded = function() return true end,
            ListSites = function() return {} end }
        PNC.GroupNeeds = { Ensure = function()
            return { hunger = 20, hydration = 80, fatigue = 70 }
        end }

        PNC.Registry.Data.npc_1 = { id = "npc_1", alive = true,
            presenceState = "abstract", x = 0, y = 0, z = 0,
            health = { current = 100, max = 100 }, weaponMode = "ranged",
            equipment = { primaryFullType = "Base.Pistol" },
            affiliation = { role = "leader" } }
        PNC.Registry.Data.npc_2 = { id = "npc_2", alive = true,
            presenceState = "abstract", x = 0, y = 0, z = 0,
            health = { current = 75, max = 100 }, weaponMode = "melee",
            equipment = { primaryFullType = "Base.Axe" },
            affiliation = { role = "raider" } }

        T.load(SERVER .. "PNC_HoomansWorldView.lua")
        T.load(SERVER .. "PNC_AbstractLocationManager.lua")
        T.load(SERVER .. "PNC_AbstractGroupManager.lua")
        T.load(SERVER .. "PNC_AbstractCombatProfile.lua")
        T.load(SERVER .. "PNC_AbstractResourceNeeds.lua")
        T.load(SERVER .. "PNC_AbstractBehaviorProfile.lua")
        T.load(SERVER .. "PNC_AbstractScavengeResolver.lua")
        T.load(SERVER .. "PNC_AbstractActionResolver.lua")
        T.load(SERVER .. "PNC_AbstractEncounterEvaluator.lua")
        T.load(SERVER .. "PNC_AbstractCasualtyResolver.lua")
        T.load(SERVER .. "PNC_AbstractRetreatResolver.lua")
        T.load(SERVER .. "PNC_AbstractCombatResolver.lua")
        T.load(SERVER .. "PNC_AbstractEncounterResolver.lua")
        T.load(SERVER .. "PNC_AbstractEncounterDetector.lua")
        T.load(SERVER .. "PNC_AbstractTraversal.lua")
        T.load(SERVER .. "PNC_WorldDirector.lua")

        PNC.HoomansWorldView.Load()
        local origin = T.truthy(PNC.AbstractLocations.RegisterSite(faction.mobile.site))
        local store = T.truthy(PNC.AbstractLocations.Register({ id = "aloc_store",
            type = "BUILDING", x = 120, y = 0, z = 0,
            tags = { COMMERCIAL = true, FOOD = true },
            resourcePotential = { food = 90, water = 20 }, danger = 5 }))
        local danger = T.truthy(PNC.AbstractLocations.Register({ id = "aloc_danger",
            type = "BUILDING", x = 80, y = 0, z = 0,
            tags = { DANGEROUS = true }, resourcePotential = { food = 5 },
            danger = 90 }))

        local group = T.truthy(PNC.AbstractGroups.Create({ id = "agroup_test",
            factionId = faction.id, groupType = "LOOTER",
            memberIds = { "npc_1", "npc_2" }, mission = "SCAVENGE",
            state = "IDLE", location = PNC.AbstractLocations.Ref(origin),
            resources = { ammo = 100, food = 20, water = 40 } }))

        local chosen = T.truthy(PNC.AbstractTraversal.ChooseDestination(group))
        T.equal(chosen.id, store.id, "food-rich destination selected")
        T.truthy(PNC.AbstractTraversal.Begin(group, chosen, worldHour))
        T.equal(group.state, "TRAVELING", "mission and state stay separate")
        T.equal(group.mission, "SCAVENGE", "mission preserved during travel")
        T.truthy(group.stateEndsAt > worldHour, "travel timer assigned")

        local refugee = T.truthy(PNC.AbstractGroups.Create({ id = "agroup_refugee",
            groupType = "REFUGEE", memberIds = {}, allowEmpty = true, mission = "IDLE", state = "IDLE",
            location = PNC.AbstractLocations.Ref(store), resources = {} }))
        T.equal(#PNC.AbstractLocations.GetGroupOccupants(store), 1,
            "occupancy registered")
        worldHour = group.stateEndsAt
        T.truthy(PNC.AbstractTraversal.Arrive(group, worldHour))
        T.equal(group.location.id, store.id, "logical arrival")
        T.equal(group.state, "PERFORMING_ACTION", "arrival starts mission action")
        T.equal(PNC.Registry.Data.npc_1.x, store.x - 1,
            "abstract member moved without body")
        T.equal(#PNC.HoomansWorldView.Registry.encounters, 1,
            "shared-location encounter detected")
        T.equal(PNC.HoomansWorldView.Registry.encounters[1].outcome, "QUEUED",
            "collision queues bounded resolution")

        PNC.SpatialIndex.QueryPlayers = function()
            return { { getX = function() return store.x end,
                getY = function() return store.y end } }
        end
        local observed = T.truthy(PNC.AbstractEncounters.Create(
            store, group, refugee, worldHour))
        T.equal(observed.outcome, "MATERIALIZATION_REQUIRED",
            "nearby player blocks abstract resolution")
        T.equal(observed.abstractResolutionAllowed, false,
            "observation safety is explicit in report")
        PNC.SpatialIndex.QueryPlayers = function() return {} end

        local highAmmo = T.truthy(PNC.AbstractCombatProfile.Get(group, true))
        T.truthy(highAmmo.combatantCount < highAmmo.memberCount,
            "role-weighted combatants differ from population")
        local cached, cacheState = PNC.AbstractCombatProfile.Get(group, false)
        T.equal(cacheState, "cached", "unchanged profile reused")
        T.near(cached.rangedPower, highAmmo.rangedPower, 0.0001, "cached power stable")
        group.resources.ammo = 1
        local lowAmmo, rebuildState = PNC.AbstractCombatProfile.Get(group, false)
        T.equal(rebuildState, "rebuilt", "ammo change invalidates signature")
        T.truthy(lowAmmo.rangedPower < highAmmo.rangedPower,
            "low ammo reduces effective ranged power")

        PNC.Registry.GetLiveZombie = function(id)
            return id == "npc_1" and {} or nil
        end
        T.equal(PNC.AbstractGroups.RefreshLOD(group, worldHour), "ACTIVE",
            "live member promotes group LOD")
        T.equal(group.state, "ACTIVE", "active group leaves strategic state machine")
        local advanced, activeReason = PNC.AbstractTraversal.Advance(group, worldHour)
        T.equal(advanced, false, "active group does not traverse abstractly")
        T.equal(activeReason, "active_simulation", "active traversal gate reason")
        PNC.Registry.GetLiveZombie = function() return nil end
        T.equal(PNC.AbstractGroups.RefreshLOD(group, worldHour), "ABSTRACT",
            "group returns to abstraction")
        T.equal(group.state, "ARRIVED", "abstract occupancy restored")

        local jobRuns = 0
        T.truthy(PNC.Scheduler.RegisterJob("test", 1, function(_, budget)
            jobRuns = jobRuns + budget return budget
        end, { budget = 3, startAt = 200 }))
        T.equal(PNC.Scheduler.PumpJobs(199), 0, "job not early")
        T.equal(PNC.Scheduler.PumpJobs(200), 1, "due job runs")
        T.equal(jobRuns, 3, "job receives work budget")
        T.equal(PNC.Scheduler.PumpJobs(200.5), 0, "interval enforced")

        local abstractSnapshot = PNC.AbstractWorldTypes.NormalizeRegistry(
            PNC.Core.DeepCopy(PNC.HoomansWorldView.Registry)
        )
        PNC.HoomansWorldView.Registry = abstractSnapshot
        PNC.HoomansWorldView.Loaded = true
        PNC.HoomansWorldView.Dirty = false
        T.equal(PNC.AbstractGroups.Get("agroup_test").location.id, "aloc_store",
            "group compatibility snapshot round-trip")
        T.truthy(PNC.AbstractGroups.Get("agroup_test").combatProfile ~= nil,
            "combat cache survives compatibility snapshot round-trip")
        T.equal(PNC.AbstractGroups.Get("agroup_test").simulation.lod, "ABSTRACT",
            "safe simulation default")

        -- Ensure the dangerous option really participated but scored lower.
        local foundDanger = false
        for _, evaluation in ipairs(group.diagnostics.destinationEvaluations or {}) do
            if evaluation.locationId == danger.id then foundDanger = true end
        end
        T.truthy(foundDanger, "bounded candidate scoring exposed for debug")
    end)

    T.test("abstract_world_simulation", function()
        -- uses shared kernel T
        local SHARED = T.path("ProjectHoomans", "shared", "PNC/Core/")
        local SERVER = T.path("ProjectHoomans", "server", "PNC/Director/")

        local function greater(left, right, label)
            if not (left > right) then error((label or "greater") .. ": "
                .. tostring(left) .. " <= " .. tostring(right)) end
        end
        local function copy(value)
            if type(value) ~= "table" then return value end
            local output = {}
            for key, item in pairs(value) do output[key] = copy(item) end
            return output
        end

        local worldHour, modData = 200, {}
        function isClient() return false end
        function isServer() return true end
        function getCell() return nil end
        function getGameTime() return { getWorldAgeHours = function() return worldHour end } end
        Events = { OnInitGlobalModData = { Add = function() end },
            OnSave = { Add = function() end } }
        ModData = { getOrCreate = function(key)
            modData[key] = modData[key] or {}; return modData[key]
        end }

        local factions, playerNearby = {}, false
        PNC = {
            Core = { IsAuthority = function() return true end, DeepCopy = copy,
                LogWarn = function() end, Clamp = function(v, a, b)
                    return math.max(a, math.min(b, v)) end, Now = function() return 0 end },
            Const = { PRESENCE_LIVE = "live", PRESENCE_CORPSE = "corpse" },
            Registry = { Data = {}, Dirty = {} },
            SpatialIndex = { QueryPlayers = function()
                return playerNearby and { { getX = function() return 0 end,
                    getY = function() return 0 end } } or {}
            end, UpdateNPC = function() end },
        }
        function PNC.Registry.Get(id) return PNC.Registry.Data[id] end
        function PNC.Registry.GetLiveZombie(_id) return nil end
        function PNC.Registry.MarkDirty(record, reason) PNC.Registry.Dirty[record.id] = reason end
        PNC.Factions = {
            Get = function(id) return factions[id] end,
            GetRelation = function(a, b)
                local faction = factions[a]
                return faction and faction.relations and faction.relations[b] or nil
            end,
            IsMobileGroup = function(value) return value and value.mobile ~= nil end,
            OnNPCDeath = function() return true end,
        }
        PNC.GroupNeeds = {
            Ensure = function(factionOrID)
                local faction = type(factionOrID) == "table" and factionOrID or factions[factionOrID]
                return faction and faction.needs or { hunger = 0, thirst = 0, fatigue = 0 }
            end,
            Restore = function(factionOrID, needType, amount)
                local faction = type(factionOrID) == "table" and factionOrID or factions[factionOrID]
                faction.needs[needType] = math.min(100, faction.needs[needType] + amount)
                return faction.needs[needType]
            end,
        }
        PNC.NPCWounds = { ApplyCombatDamage = function(record, _, event)
            record.health.current = math.max(1, record.health.current - event.amount)
            record.wounds = record.wounds or {}
            record.wounds[#record.wounds + 1] = { type = event.woundType, damage = event.amount }
            PNC.Registry.MarkDirty(record, "wounds")
            return true, { outcome = "wounded", woundType = event.woundType,
                damage = event.amount }
        end }
        PNC.Health = { Kill = function(record)
            record.alive = false; record.health.current = 0; record.health.state = "dead"
            PNC.Registry.MarkDirty(record, "health")
            return true
        end }

        T.load(SHARED .. "Director/PNC_DirectorConfig.lua")
        T.load(SHARED .. "Director/PNC_AbstractWorldTypes.lua")
        T.load(SHARED .. "Factions/PNC_FactionConstants.lua")
        T.load(SHARED .. "Scheduling/PNC_Scheduler.lua")
        T.load(SERVER .. "PNC_HoomansWorldView.lua")
        T.load(SERVER .. "PNC_AbstractLocationManager.lua")
        T.load(SERVER .. "PNC_AbstractGroupManager.lua")
        T.load(SERVER .. "PNC_AbstractCombatProfile.lua")
        T.load(SERVER .. "PNC_AbstractResourceNeeds.lua")
        T.load(SERVER .. "PNC_AbstractBehaviorProfile.lua")
        T.load(SERVER .. "PNC_AbstractScavengeResolver.lua")
        T.load(SERVER .. "PNC_AbstractActionResolver.lua")
        T.load(SERVER .. "PNC_AbstractEncounterEvaluator.lua")
        T.load(SERVER .. "PNC_AbstractCasualtyResolver.lua")
        T.load(SERVER .. "PNC_AbstractRetreatResolver.lua")
        T.load(SERVER .. "PNC_AbstractCombatResolver.lua")
        T.load(SERVER .. "PNC_AbstractEncounterResolver.lua")
        T.load(SERVER .. "PNC_AbstractEncounterDetector.lua")
        T.load(SERVER .. "PNC_AbstractTraversal.lua")

        PNC.HoomansWorldView.Load()

        local function faction(id, archetype, needs)
            local value = { id = id, archetypeID = archetype, needs = needs,
                memberIDs = {}, relations = {}, mobile = { active = true } }
            factions[id] = value
            return value
        end
        local function npc(id, factionValue, role, weapon, health)
            local record = { id = id, alive = true, presenceState = "abstract",
                health = { current = health or 100, max = 100, state = "normal" },
                runtime = {}, equipment = { primaryFullType = weapon or "" },
                affiliation = { factionID = factionValue.id, role = role or "civilian" } }
            PNC.Registry.Data[id] = record
            factionValue.memberIDs[id] = true
            return record
        end
        local function group(id, factionValue, groupType, location, resources, memberIds)
            return T.truthy(PNC.AbstractGroups.Create({ id = id, factionId = factionValue.id,
                groupType = groupType, memberIds = memberIds or {}, allowEmpty = #(memberIds or {}) == 0,
                mission = "SCAVENGE", state = "IDLE", location = PNC.AbstractLocations.Ref(location),
                resources = resources or {}, morale = 0.65 }))
        end

        local origin = T.truthy(PNC.AbstractLocations.Register({ id = "aloc_origin",
            type = "BUILDING", x = 0, y = 0, z = 0, tags = { SAFE = true },
            resourcePotential = {} }))
        local foodSite = T.truthy(PNC.AbstractLocations.Register({ id = "aloc_food",
            type = "BUILDING", x = 100, y = 0, z = 0, tags = { FOOD = true },
            resourcePotential = { food = 90, water = 5, ammo = 4 }, scavengedLevel = 10 }))
        local waterSite = T.truthy(PNC.AbstractLocations.Register({ id = "aloc_water",
            type = "BUILDING", x = 0, y = 100, z = 0, tags = { WATER = true },
            resourcePotential = { food = 5, water = 90 }, scavengedLevel = 10 }))
        local safeSite = T.truthy(PNC.AbstractLocations.Register({ id = "aloc_safe",
            type = "BUILDING", x = -120, y = 0, z = 0, tags = { SAFE = true },
            resourcePotential = { food = 20, water = 20 } }))

        local scavFaction = faction("faction_scav", "refugee",
            { hunger = 0.92, thirst = 0.10, fatigue = 0.20 })
        local scavenger = npc("npc_scav", scavFaction, "scavenger", "Base.Axe")
        local scavGroup = group("agroup_scav", scavFaction, "SCAVENGER", origin,
            { food = 0, water = 30, ammo = 0, medical = 0 }, { scavenger.id })
        local chosen = T.truthy(PNC.AbstractTraversal.ChooseDestination(scavGroup))
        T.equal(chosen.id, foodSite.id, "food shortage weights destination")
        T.truthy(PNC.AbstractTraversal.Begin(scavGroup, foodSite, worldHour))
        worldHour = scavGroup.stateEndsAt
        T.truthy(PNC.AbstractTraversal.Arrive(scavGroup, worldHour))
        T.equal(scavGroup.state, "PERFORMING_ACTION", "arrival begins action")
        local actionCopy = copy(scavGroup.action)
        local deterministicA = PNC.AbstractScavengeResolver.Calculate(scavGroup, foodSite, actionCopy)
        local deterministicB = PNC.AbstractScavengeResolver.Calculate(scavGroup, foodSite, actionCopy)
        T.equal(deterministicA.yields.food, deterministicB.yields.food,
            "same action seed reproduces yield")
        local lowDepletion = deterministicA.yields.food
        local savedLevel = foodSite.scavengedLevel
        foodSite.scavengedLevel = 92
        local depleted = PNC.AbstractScavengeResolver.Calculate(scavGroup, foodSite, actionCopy)
        greater(lowDepletion, depleted.yields.food, "depletion lowers yield")
        foodSite.scavengedLevel = savedLevel
        local foodBefore = scavGroup.resources.food
        worldHour = scavGroup.action.endsAt
        local scavenged = T.truthy(PNC.AbstractActions.Complete(scavGroup, worldHour))
        greater(scavGroup.resources.food, foodBefore, "scavenge adds food")
        greater(foodSite.scavengedLevel, savedLevel, "scavenge depletes location")
        T.equal(scavGroup.state, "ACTION_COMPLETE", "action lifecycle completes explicitly")
        T.truthy(scavenged.components.food.need > scavenged.components.water.need,
            "yield diagnostics expose need weights")

        local waterFaction = faction("faction_water", "refugee",
            { hunger = 0.05, thirst = 0.95, fatigue = 0.20 })
        local waterGroup = group("agroup_water", waterFaction, "SCAVENGER", origin,
            { food = 30, water = 0 }, {})
        T.equal(T.truthy(PNC.AbstractTraversal.ChooseDestination(waterGroup)).id, waterSite.id,
            "water shortage weights destination")

        local looterFaction = faction("faction_looter", "looter",
            { hunger = 0.10, thirst = 0.10, fatigue = 0.10 })
        local refugeeFaction = faction("faction_refugee", "refugee",
            { hunger = 0.30, thirst = 0.30, fatigue = 0.30 })
        local looterIds = {}
        for index = 1, 5 do
            local record = npc("npc_looter_" .. index, looterFaction,
                index == 1 and "leader" or "raider", "Base.AssaultRifle")
            looterIds[#looterIds + 1] = record.id
        end
        local refugeeIds = {}
        for index = 1, 8 do
            local role = index <= 2 and "guard" or "civilian"
            local weapon = index <= 2 and "Base.Pistol" or ""
            local record = npc("npc_refugee_" .. index, refugeeFaction, role, weapon)
            refugeeIds[#refugeeIds + 1] = record.id
        end
        local looters = group("agroup_looters", looterFaction, "LOOTER", origin,
            { food = 50, water = 50, ammo = 100, medical = 10 }, looterIds)
        local refugees = group("agroup_refugees", refugeeFaction, "REFUGEE", origin,
            { food = 45, water = 30, ammo = 10, medical = 4 }, refugeeIds)
        local looterProfile = T.truthy(PNC.AbstractCombatProfile.Get(looters, true))
        local refugeeProfile = T.truthy(PNC.AbstractCombatProfile.Get(refugees, true))
        greater(looterProfile.overallPower, refugeeProfile.overallPower,
            "combatants and arms outweigh raw population")
        local context = T.truthy(PNC.AbstractEncounterEvaluator.BuildContext({ id = "encounter_test",
            seed = 12345, abstractResolutionAllowed = true }, looters, refugees, origin))
        local intents = PNC.AbstractEncounterEvaluator.Evaluate(context, looters, refugees)
        T.truthy(intents[looters.id].scores.EXTORT > intents[looters.id].scores.FLEE,
            "looters favor hostile acquisition against weak target")
        T.truthy(intents[refugees.id].scores.FLEE > intents[refugees.id].scores.ATTACK,
            "refugees favor flight from armed looters")

        local armedFaction = faction("faction_armed_refugee", "refugee",
            { hunger = 0.10, thirst = 0.10, fatigue = 0.10 })
        local armedIds = {}
        for index = 1, 9 do
            local record = npc("npc_armed_refugee_" .. index, armedFaction,
                "guard", "Base.AssaultRifle")
            armedIds[#armedIds + 1] = record.id
        end
        local armedRefugees = group("agroup_armed_refugees", armedFaction,
            "REFUGEE", origin, { food = 80, water = 80, ammo = 180,
                medical = 20 }, armedIds)
        local outmatchedContext = T.truthy(PNC.AbstractEncounterEvaluator.BuildContext({
            id = "encounter_outmatched", seed = 7331, abstractResolutionAllowed = true },
            looters, armedRefugees, origin))
        local outmatchedIntent = PNC.AbstractEncounterEvaluator.Evaluate(
            outmatchedContext, looters, armedRefugees)[looters.id]
        T.truthy(outmatchedIntent.scores.AVOID > outmatchedIntent.scores.ATTACK,
            "looters avoid overwhelmingly armed refugees")

        looterFaction.relations[refugeeFaction.id] = { state = "friendly", standing = 60,
            allied = true }
        local friendlyContext = T.truthy(PNC.AbstractEncounterEvaluator.BuildContext({
            id = "encounter_friendly", seed = 44, abstractResolutionAllowed = true },
            looters, refugees, origin))
        local friendlyIntent = PNC.AbstractEncounterEvaluator.Evaluate(
            friendlyContext, looters, refugees)[looters.id]
        T.truthy(friendlyIntent.scores.IGNORE > friendlyIntent.scores.ATTACK,
            "friendly relationship suppresses attack")
        looterFaction.relations[refugeeFaction.id] = nil

        local suppliedContext = PNC.AbstractBehaviorProfile.GetContext(looters, looterProfile)
        looterFaction.needs.hunger, looterFaction.needs.thirst = 1, 1
        looters.resources.food, looters.resources.water = 0, 0
        local desperateContext = PNC.AbstractBehaviorProfile.GetContext(looters, looterProfile)
        greater(desperateContext.desperation, suppliedContext.desperation,
            "critical needs increase desperation")
        local suppliedScore = PNC.AbstractEncounterEvaluator.Score(looters,
            suppliedContext, context.initiatorThreat, context.relationship, 91)
        local desperateScore = PNC.AbstractEncounterEvaluator.Score(looters,
            desperateContext, context.initiatorThreat, context.relationship, 91)
        greater(desperateScore.scores.EXTORT, suppliedScore.scores.EXTORT,
            "desperation increases extortion utility")

        -- End-to-end extortion: queue, evaluate, bounded transfer, no combat on compliance.
        looters.resources.food, looters.resources.water = 50, 50
        looterFaction.needs.hunger, looterFaction.needs.thirst = 0.10, 0.10
        local extortReport = T.truthy(PNC.AbstractEncounters.Create(origin, looters, refugees,
            worldHour + 3))
        PNC.AbstractEncounterResolver.ProcessBatch(worldHour, 1)
        T.truthy(extortReport.intentScores ~= nil, "encounter stores intent diagnostics")
        T.truthy(extortReport.outcome == "EXTORT_COMPLIED"
            or extortReport.outcome == "ROB_COMPLIED", "strong looters can coerce compliance")
        T.truthy(extortReport.combatResult == nil, "compliance avoids combat")
        for _, value in pairs(refugees.resources) do T.truthy(value >= 0,
            "resource transfer never goes negative") end
        local refusalTarget = { id = refugees.id }
        local refusalActor = { id = looters.id }
        local calmRefusal = PNC.AbstractEncounterResolver.EvaluateHostileResponse(
            refusalActor, refusalTarget,
            { components = { aggression = 0.1, desperation = 0, advantage = 0 } },
            { components = { caution = 0, relativeStrength = 1, morale = 1 } },
            "EXTORT", 12)
        T.equal(calmRefusal, "REFUSE", "failed extortion does not always escalate")
        local violentRefusal = PNC.AbstractEncounterResolver.EvaluateHostileResponse(
            refusalActor, refusalTarget,
            { components = { aggression = 1, desperation = 1, advantage = 1 } },
            { components = { caution = 0, relativeStrength = 1, morale = 1 } },
            "EXTORT", 12)
        T.equal(violentRefusal, "RESIST_ATTACK",
            "failed extortion escalates only with justified hostile utility")

        -- Ammo affects cached capability and is expended by combat.
        local highRanged = T.truthy(PNC.AbstractCombatProfile.Get(looters, true)).rangedPower
        looters.resources.ammo = 1
        local lowRanged = T.truthy(PNC.AbstractCombatProfile.Get(looters, false)).rangedPower
        greater(highRanged, lowRanged, "critical ammo lowers ranged contribution")
        looters.resources.ammo = 80
        local combatContext = T.truthy(PNC.AbstractEncounterEvaluator.BuildContext({
            id = "encounter_combat", seed = 9981, abstractResolutionAllowed = true },
            looters, refugees, origin))
        local ammoBefore = looters.resources.ammo
        local combatResult = PNC.AbstractCombatResolver.Resolve(
            combatContext, looters, refugees, origin)
        T.truthy(combatResult.rounds <= PNC.DirectorConfig.CombatResolution.MAX_ABSTRACT_COMBAT_ROUNDS,
            "combat rounds are hard bounded")
        T.truthy(looters.resources.ammo < ammoBefore, "abstract combat consumes ammo")
        local retreatCheck = PNC.AbstractRetreatResolver.Decide(refugees, 0.15, 0.25,
            0.6, 0.8, 1, PNC.AbstractBehaviorProfile.GetContext(refugees), 81)
        T.truthy(retreatCheck.attempted, "outmatched low-morale refugees attempt retreat")

        -- Forced aggregate casualties exercise canonical persistent injury/death adapters.
        local casualtyTarget = refugees.memberIds[1]
        local deathTarget = refugees.memberIds[2]
        local applied = PNC.AbstractCasualtyResolver.Apply(refugees,
            { SERIOUS = 1, DEAD = 1 }, 551, looters.id)
        T.equal(#applied.injuries, 1, "actual NPC receives persistent injury")
        T.equal(#applied.deaths, 1, "actual NPC receives persistent death")
        T.truthy(PNC.Registry.Data[applied.injuries[1].npcId].wounds ~= nil,
            "canonical wound representation used")
        T.equal(PNC.Registry.Data[applied.deaths[1]].alive, false,
            "canonical record marked dead")
        T.truthy(refugees.combatProfileDirty, "casualties invalidate combat profile")
        T.truthy(casualtyTarget ~= deathTarget, "distinct members selected")

        -- Observation safety is checked at detection and never queues mutations.
        local observedFactionA = faction("faction_observed_a", "looter",
            { hunger = 0.80, thirst = 0.80, fatigue = 0.20 })
        local observedFactionB = faction("faction_observed_b", "refugee",
            { hunger = 0.80, thirst = 0.80, fatigue = 0.20 })
        local observedA = group("agroup_observed_a", observedFactionA, "LOOTER", origin,
            { food = 10, water = 10 }, {})
        local observedB = group("agroup_observed_b", observedFactionB, "REFUGEE", origin,
            { food = 10, water = 10 }, {})
        playerNearby = true
        local beforeObserved = copy(observedB.resources)
        local observedReport = T.truthy(PNC.AbstractEncounters.Create(origin,
            observedA, observedB, worldHour + 6))
        T.equal(observedReport.outcome, "MATERIALIZATION_REQUIRED",
            "player observation blocks abstract resolution")
        T.equal(observedB.resources.food, beforeObserved.food,
            "observation blocks resource mutation")
        playerNearby = false

        -- Pair cooldown and participant lock prevent repeat/reentrant resolution.
        local firstDetect = PNC.AbstractEncounters.DetectAt(origin, observedA, worldHour + 9)
        local secondDetect = PNC.AbstractEncounters.DetectAt(origin, observedA, worldHour + 9.1)
        T.truthy(#firstDetect >= 1, "first occupancy collision detected")
        T.equal(#secondDetect, 0, "same occupancy collision deduplicated")
        observedA.activeEncounterId = "encounter_lock"
        local pending = firstDetect[1]
        local resolved, lockedReason = PNC.AbstractEncounterResolver.Resolve(pending)
        T.equal(resolved, nil, "active participant cannot resolve twice")
        T.equal(lockedReason, "participant_locked", "reentrancy lock reason")
        observedA.activeEncounterId = nil

        local queueBefore = #PNC.AbstractEncounterResolver.Queue
        T.truthy(queueBefore > 0, "collisions accumulate in bounded encounter queue")
        PNC.AbstractEncounterResolver.ProcessBatch(worldHour, 1)
        T.equal(#PNC.AbstractEncounterResolver.Queue, queueBefore - 1,
            "encounter processing respects one-item budget")
        local queueGuard = 0
        while #PNC.AbstractEncounterResolver.Queue > 0 and queueGuard < 100 do
            PNC.AbstractEncounterResolver.ProcessBatch(worldHour, 1)
            queueGuard = queueGuard + 1
        end
        T.equal(#PNC.AbstractEncounterResolver.Queue, 0,
            "budgeted encounter queue eventually drains")

        local actionBudgetGroups = {}
        for index = 1, 3 do
            local actionFaction = faction("faction_action_" .. index, "refugee",
                { hunger = 0.50, thirst = 0.50, fatigue = 0.20 })
            local actionMember = npc("npc_action_" .. index, actionFaction,
                "scavenger", "Base.Axe")
            local actionGroup = group("agroup_action_" .. index, actionFaction,
                "SCAVENGER", safeSite, { food = 0, water = 0 }, { actionMember.id })
            T.truthy(PNC.AbstractActions.Start(actionGroup, "SCAVENGE", worldHour,
                { duration = 0 }))
            actionBudgetGroups[#actionBudgetGroups + 1] = actionGroup
        end
        local completedBefore = PNC.AbstractActions.Metrics.completed
        PNC.AbstractActions.AdvanceBatch(worldHour, 1)
        T.equal(PNC.AbstractActions.Metrics.completed, completedBefore + 1,
            "action processing respects one-group budget")
        PNC.AbstractActions.AdvanceBatch(worldHour, 3)
        T.equal(PNC.AbstractActions.Metrics.completed, completedBefore + 3,
            "rotating action budget eventually completes all groups")

        local persistedActionFaction = faction("faction_action_persist", "refugee",
            { hunger = 0.40, thirst = 0.40, fatigue = 0.20 })
        local persistedActionMember = npc("npc_action_persist", persistedActionFaction,
            "scavenger", "Base.Axe")
        local persistedActionGroup = group("agroup_action_persist", persistedActionFaction,
            "SCAVENGER", safeSite, { food = 0, water = 0 },
            { persistedActionMember.id })
        T.truthy(PNC.AbstractActions.Start(persistedActionGroup, "SCAVENGE", worldHour,
            { duration = 2 }))

        -- Compatibility snapshot normalization retains completed mutations and safely
        -- normalizes optional action state without exercising retired ModData storage.
        local phase2Snapshot = PNC.AbstractWorldTypes.NormalizeRegistry(
            PNC.Core.DeepCopy(PNC.HoomansWorldView.Registry)
        )
        PNC.HoomansWorldView.Registry = phase2Snapshot
        PNC.HoomansWorldView.Loaded = true
        PNC.HoomansWorldView.Dirty = false
        local reloaded = T.truthy(PNC.AbstractGroups.Get(refugees.id))
        T.truthy(reloaded.combatProfileDirty, "dirty profile survives reload")
        T.truthy(reloaded.morale >= 0 and reloaded.morale <= 1, "morale survives reload")
        local deadStillMember = false
        for _, npcID in ipairs(reloaded.memberIds) do
            if npcID == applied.deaths[1] then deadStillMember = true end
        end
        T.equal(deadStillMember, false, "dead member remains reconciled after reload")
        T.truthy(PNC.Registry.Data[applied.injuries[1].npcId].wounds ~= nil,
            "canonical injury remains after abstract registry reload")
        local reloadedAction = T.truthy(PNC.AbstractGroups.Get(persistedActionGroup.id))
        T.equal(reloadedAction.state, "PERFORMING_ACTION",
            "active action state survives reload")
        T.equal(reloadedAction.action.seed, persistedActionGroup.action.seed,
            "active action seed survives reload")
    end)

    T.test("abstract_world_soak", function()
        -- uses shared kernel T
        T.load("tests/support/npc_foundation_fixture.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Base/PNC_Sandbox.lua")
        T.load("ProjectHoomans", "server", "PNC/Director/PNC_AbstractCombatProfile.lua")
        T.load("ProjectHoomans", "server", "PNC/Director/PNC_AbstractAftermathService.lua")
        T.load("ProjectHoomans", "server", "PNC/Director/PNC_AbstractHazardResolver.lua")

        local function assertTrue(cond, label)
            if not cond then error((label or "assertTrue") .. " failed") end
        end

        local CorridorGraph = require "PsychopatzCore/World/SurvivorWorld/Traversal/PsychopatzSurvivorWorldCorridorGraph"
        local RoutePlanner = require "PsychopatzCore/World/SurvivorWorld/Traversal/PsychopatzSurvivorWorldRoutePlanner"
        local GroupJourney = require "PsychopatzCore/World/SurvivorWorld/Traversal/PsychopatzSurvivorWorldGroupJourney"

        local Aftermath = PNC.AbstractAftermathService
        local Hazard = PNC.AbstractHazardResolver
        local Profile = PNC.AbstractCombatProfile

        -- Track aired radio broadcasts via PsychopatzCore.RadioEphemeralSignals.
        local Ephemeral = require "PsychopatzCore/Radio/PsychopatzRadioEphemeralSignals"
        Ephemeral.ResetForTests()
        local airedMessages = {}
        local prevPublish = Ephemeral.Publish
        Ephemeral.Publish = function(spec, at)
            airedMessages[#airedMessages + 1] = spec
            return prevPublish(spec, at)
        end

        -- Mock IsoMetaGrid with deterministic roads + zombie intensity hotspots.
        local prevGetWorld = _G.getWorld
        _G.getWorld = function()
            return {
                getMetaGrid = function()
                    return {
                        getZonesIntersecting = function(_, x, y, z, w, h)
                            return {
                                size = function() return 2 end,
                                get = function(_, idx)
                                    local gx = x + (idx == 0 and 80 or 220)
                                    local gy = y + (idx == 0 and 120 or 180)
                                    return {
                                        getType = function() return "Nav" end,
                                        getX = function() return gx end,
                                        getY = function() return gy end,
                                        getWidth = function() return 10 end,
                                        getHeight = function() return 10 end,
                                    }
                                end,
                            }
                        end,
                        getChunkData = function(_, cx, cy)
                            return {
                                getZombieIntensity = function()
                                    if (cx + cy) % 7 == 0 then return 130 end
                                    return 25
                                end,
                            }
                        end,
                        getBuildingsIntersecting = function(_, x, y)
                            return {
                                size = function() return 1 end,
                                get = function()
                                    return {
                                        getX = function() return x + 20 end,
                                        getY = function() return y + 20 end,
                                        getW = function() return 8 end,
                                        getH = function() return 8 end,
                                    }
                                end,
                            }
                        end,
                    }
                end,
            }
        end

        CorridorGraph.Reset()
        CorridorGraph.SetWorldSeed(424242)
        CorridorGraph.RegisterSettlementNode("settlement:home", 1000, 1000, 0, { label = "Home" })
        CorridorGraph.RegisterSettlementNode("settlement:north", 1600, 1000, 0, { label = "North" })

        -- 100 NPCs across 25 traveling groups + 4 MP players spread across the map.
        local groups = {}
        local npcs = {}
        for g = 1, 25 do
            local members = {}
            for m = 1, 4 do
                local idx = (g - 1) * 4 + m
                local npc = {
                    id = "soak_npc_" .. idx,
                    name = "Survivor " .. idx,
                    alive = true,
                    recruited = (g <= 2),
                    x = 1000 + (g * 20),
                    y = 1000 + ((g % 5) * 30),
                    z = 0,
                    health = { current = 100, max = 100 },
                    affiliation = { role = (m == 1 and "guard" or "civilian") },
                    equipment = {
                        primaryFullType = (m == 1 and "Base.Shotgun" or "Base.BaseballBat"),
                        ammoCount = (m == 1 and 24 or 0),
                        wornItems = (m == 1 and { "Base.Jacket_Leather" } or {}),
                    },
                }
                npcs[npc.id] = npc
                members[#members + 1] = npc
            end
            local origin = { x = 1000 + (g * 15), y = 1000 + (g * 10), z = 0 }
            local dest = { x = 1600 - (g * 10), y = 1200 + (g * 5), z = 0 }
            local journey = GroupJourney.New("soak_grp_" .. g, {
                origin = origin,
                destination = dest,
                speed = 45,
                startAt = 0,
                mode = "abstract",
            }, 0)
            assertTrue(journey ~= nil, "journey created for soak_grp_" .. g)
            groups[g] = {
                id = "soak_grp_" .. g,
                members = members,
                journey = journey,
            }
        end

        local t0 = os.clock()
        for tick = 1, 100 do
            local worldHour = tick * 0.25
            for g = 1, #groups do
                local grp = groups[g]
                local updated = GroupJourney.Advance(grp.journey, worldHour)
                if updated then grp.journey = updated end
                if tick % 10 == 0 and g <= 8 then
                    Hazard.ResolveForParticipants(
                        grp.members,
                        grp.journey.x,
                        grp.journey.y,
                        worldHour,
                        {
                            entityId = grp.id,
                            isPlayerColonist = (g <= 2),
                        }
                    )
                end
            end
            Aftermath.PruneExpired(worldHour)
        end
        local elapsed = os.clock() - t0

        assertTrue(elapsed < 2.0, "100-NPC 100-tick soak finished quickly (elapsed=" .. string.format("%.3fs", elapsed) .. ")")
        assertTrue(#Aftermath.Sites <= Aftermath.MAX_SITES, "aftermath sites bounded to MAX_SITES")
        assertTrue(#Hazard.RecentEvents <= Hazard.MAX_RECENT_EVENTS, "hazard recentEvents bounded")
        assertTrue(#Aftermath.RecentBroadcasts <= Aftermath.MAX_BROADCASTS, "radio broadcasts bounded")

        -- Trigger an explicit SOS outcome and verify aftermath site + radio broadcast + TTL expiry.
        local prevSandbox = _G.SandboxVars
        _G.SandboxVars = {
            ProjectHoomans = {
                OffCameraColonistSOSChance = 100.0,
                OffCameraColonistSOSItemLossPercent = 50.0,
            },
        }
        local beforeAired = #airedMessages
        local sosOutcome = Hazard.ApplyColonistLossPolicy(npcs["soak_npc_1"], 1250, 1150, 50.0, "soak_test", "soak_sos_1")
        assertTrue(sosOutcome == "SOS", "explicit SOS triggered")
        assertTrue(#airedMessages > beforeAired, "SOS published through PsychopatzCore.RadioEphemeralSignals")
        assertTrue(#Aftermath.Sites >= 1, "SOS registered aftermath site")

        -- Advance past TTL (50 + 48 + 1 = 99h) and verify pruning.
        Aftermath.PruneExpired(105.0)
        assertTrue(#Aftermath.Sites == 0, "expired aftermath sites pruned cleanly after TTL")

        -- Verify deterministic save-seed route repeatability.
        local r1 = RoutePlanner.PlanRoute({ x = 1000, y = 1000 }, { x = 1600, y = 1000 })
        CorridorGraph.Reset()
        CorridorGraph.SetWorldSeed(424242)
        CorridorGraph.RegisterSettlementNode("settlement:home", 1000, 1000, 0, { label = "Home" })
        CorridorGraph.RegisterSettlementNode("settlement:north", 1600, 1000, 0, { label = "North" })
        local r2 = RoutePlanner.PlanRoute({ x = 1000, y = 1000 }, { x = 1600, y = 1000 })
        assertTrue(r1 ~= nil and r2 ~= nil and #r1.points == #r2.points, "same save seed reproduces identical corridor route")

        _G.SandboxVars = prevSandbox
        _G.getWorld = prevGetWorld
        Ephemeral.Publish = prevPublish
        Ephemeral.ResetForTests()
        print(string.format("PASS: pnc_abstract_world_soak_smoke (100 NPCs x 100 ticks in %.3fs)", elapsed))
    end)

    T.test("animation_scene_debug_routes", function()
        -- uses shared kernel T
        local ROOT =
            T.path("ProjectHoomans", "root", "")
        local api = T.read(
            ROOT .. "shared/PNC/Core/API/PNC_API.lua"
        ) .. T.read(
            "ProjectHoomans",
            "shared",
            "PNC/Core/API/PNC_API/DebugCommands.lua"
        )
        local serverRoute = T.read(
            ROOT .. "server/PNC/Networking/Handlers/"
                .. "PNC_ServerDebugCommandHandler.lua"
        ) .. T.read(
            ROOT .. "server/PNC/Networking/Handlers/"
                .. "ServerDebugCommandHandler/"
                .. "PNC_ServerDebugCommandHandler_ApiActions.lua"
        )
        local context = T.read(
            ROOT
                .. "client/PNC/UI/Context/Providers/"
                .. "PNC_ContextProvider_Debug.lua"
        )
        local window = T.read(
            ROOT
                .. "client/PNC/UI/AnimationStudio/"
                .. "PNC_AnimationStudio_ScenesTab.lua"
        ) .. T.read(
            ROOT
                .. "client/PNC/Debug/"
                .. "PNC_AnimationSceneDebugModel.lua"
        )

        local actions = {
            "animation_scene_play",
            "animation_scene_pool_step",
            "animation_scene_pool_start",
            "animation_scene_stop",
        }

        for _, action in ipairs(actions) do
            T.truthy(string.find(api, action, 1, true),
                "API route missing " .. action)
            T.truthy(string.find(serverRoute, action, 1, true),
                "server route missing " .. action)
            T.truthy(string.find(window, action, 1, true),
                "scene lab route missing " .. action)
        end

        T.truthy(string.find(
            context,
            "UI_PNC_Debug_AnimationStudio",
            1,
            true
        ), "NPC context menu does not expose Animation Studio")
        T.truthy(string.find(
            window,
            "PNC.AnimationScenes.List()",
            1,
            true
        ), "scene lab is not driven by the live registry")
    end)

    T.test("chronology_world_events_demeanor", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "server" },
            { "PsychopatzCore", "shared" },
            { "PsychopatzCore", "common" },
        })

        local deliveredBeats = {}
        local damageCalls = {}
        local sceneFacts = {}

        isServer = function() return true end
        isClient = function() return false end

        local worldAgeNow = 0
        getGameTime = function()
            return {
                getWorldAgeHours = function() return worldAgeNow end,
            }
        end

        PsychopatzCore = {
            RuntimeRole = {
                AllowsServerCode = function() return true end,
            },
        }

        local EventBus = require "PsychopatzCore/Events/PC_EventBus"
        local ScopedWorldEvents = require "PsychopatzCore/WorldEvents/PsychopatzScopedWorldEvents"
        local CoreWKG = require "PsychopatzCore/WorldKnowledge/PsychopatzWorldKnowledge"
        local PopReg = require "PsychopatzCore/World/SurvivorWorld/Generation/PsychopatzPopulationRegistry"
        PsychopatzCore.SurvivorWorld = PsychopatzCore.SurvivorWorld or {}
        PsychopatzCore.SurvivorWorld.PopulationRegistry = PopReg
        require "PsychopatzCore/Definitions/PopulationEntries/LooterBand"
        require "PsychopatzCore/Definitions/PopulationEntries/RefugeeGroup"
        require "PsychopatzCore/Definitions/PopulationEntries/ScavengerCrew"
        require "PsychopatzCore/Definitions/PopulationEntries/SettlerCommunity"

        local records = {}
        local factions = {}
        local groups = {}

        PNC = {
            Const = {
                PRESENCE_LIVE = "live",
                PRESENCE_ABSTRACT = "abstract",
                TICK_ABSTRACT_MS = 1000,
                TICK_LIVE_COLD_MS = 500,
                TICK_LIVE_WARM_MS = 250,
                TICK_LIVE_HOT_MS = 75,
                SCHEDULER_MAX_RECORDS_PER_TICK = 24,
                SCHEDULER_MAX_JOBS_PER_TICK = 4,
            },
            EventTypes = {
                NPC_NEED_CRITICAL_DAMAGE = "NPC_NEED_CRITICAL_DAMAGE",
            },
            Core = {
                IsAuthority = function() return true end,
                IsClientOnly = function() return false end,
                Now = function() return worldAgeNow * 3600000 end,
                NowWorldAgeHours = function() return worldAgeNow end,
                GenerateID = function(prefix) return tostring(prefix or "id") .. "_1" end,
                DeepCopy = function(val)
                    if type(val) ~= "table" then return val end
                    local out = {}
                    for k, v in pairs(val) do out[k] = PNC.Core.DeepCopy(v) end
                    return out
                end,
                ForEachPlayer = function(cb)
                    cb({
                        getX = function() return 100 end,
                        getY = function() return 100 end,
                        getZ = function() return 0 end,
                        getOnlineID = function() return 1 end,
                        getUsername = function() return "tester" end,
                    })
                end,
            },
            Perception = {
                CanSeeWorldObject = function() return true end,
            },
            Network = {
                SendConversationRelationshipForNPC = function(player, npcId, ev, payload)
                    deliveredBeats[#deliveredBeats + 1] = {
                        npcId = npcId,
                        eventType = ev,
                        payload = payload,
                    }
                    return true
                end,
            },
            Registry = {
                Data = records,
                Get = function(id) return records[tostring(id or "")] end,
                MarkDirty = function() end,
            },
            Factions = {
                Get = function(id) return factions[tostring(id or "")] end,
                IsMobileGroup = function(f) return type(f) == "table" and f.isMobile == true end,
                SetNeeds = function(id, state)
                    local f = factions[tostring(id or "")]
                    if not f then return nil end
                    f.needs = state
                    return state
                end,
            },
            Health = {
                Ensure = function(rec)
                    rec.health = rec.health or { current = 100, max = 100, body = { wholeBodyAilments = {} } }
                    rec.health.body = rec.health.body or { wholeBodyAilments = {} }
                    rec.health.body.wholeBodyAilments = rec.health.body.wholeBodyAilments or {}
                    return rec.health
                end,
                ApplyDamage = function(rec, body, spec)
                    local amt = tonumber(spec and spec.amount) or 0
                    rec.health.current = math.max(0, (tonumber(rec.health.current) or 100) - amt)
                    damageCalls[#damageCalls + 1] = {
                        npcId = rec.id,
                        amount = amt,
                        damageType = spec and spec.type,
                    }
                    return true
                end,
            },
            DirectorConfig = {
                RESOURCE_CATEGORIES = { "food", "water", "ammo", "medical", "materials" },
                Scavenging = {
                    DURATION_MIN_HOURS = 1,
                    DURATION_MAX_HOURS = 2,
                    BASE_YIELD_SCALE = 0.22,
                    MIN_REMAINING_FACTOR = 0.04,
                    VARIANCE_MIN = 0.90,
                    VARIANCE_MAX = 1.10,
                    EFFECTIVE_SCAVENGER_EXPONENT = 0.62,
                    DEPLETION_BASE = 2.5,
                    DEPLETION_PER_YIELD = 0.07,
                    MAX_YIELD_PER_RESOURCE = 40,
                    NEED_YIELD_BONUS = 0.35,
                    NEED_RESTORE_PER_RESOURCE = { food = 0.7, water = 0.9 },
                },
                Population = {
                    GROUP_ARCHETYPE_WEIGHTS = {
                        REFUGEE = 0.28,
                        LOOTER = 0.20,
                        WANDERER = 0.25,
                        TRADER = 0.15,
                        SCAVENGER = 0.12,
                    },
                },
            },
            HoomansWorldView = {
                WorldAgeHours = function() return worldAgeNow end,
                Touch = function() end,
                Emit = function() end,
            },
            AbstractGroups = {
                Get = function(id) return groups[tostring(id or "")] end,
            },
            AbstractLocations = {},
            AbstractResourceNeeds = {
                Get = function() return { food = 0.5, water = 0.5 } end,
            },
            PopulationSectors = {
                GroupIDs = {},
                Get = function(id) return { id = id, regionID = "region_knox" } end,
                WorldSeed = function() return 123456, "PNC-123456" end,
                WeightedChoice = function(weights) return "LOOTER" end,
            },
            PopulationBudget = {
                WorldAgeWeights = function()
                    return { refugee = 1.0, established = 1.0 }
                end,
            },
            Sandbox = {
                PlayerOwnedNPCNeedMortalityEnabled = function() return true end,
            },
        }

        -- Load shared & server modules under test
        T.load("ProjectHoomans", "shared", "PNC/Core/Scheduling/PNC_Scheduler.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Needs/PNC_NeedsDefinitions.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Needs/PNC_NeedsUtils.lua")
        T.load("ProjectHoomans", "shared", "PNC/ConvoEngine/DispositionProjection.lua")
        T.load("ProjectHoomans", "shared", "PNC/WorldKnowledge/PNC_WorldKnowledge.lua")
        T.load("ProjectHoomans", "shared", "PNC/WorldKnowledge/PNC_WorldKnowledge_PZ.lua")
        T.load("ProjectHoomans", "shared", "PNC/ConvoEngine/Social/Reaction.lua")
        require("tests.dialogue_test_loader").loadAll()
        T.load("ProjectHoomans", "shared", "PNC/ConvoEngine/Dialogue/LocalResponse_Core.lua")
        T.load("ProjectHoomans", "shared", "PNC/ConvoEngine/Dialogue/LocalResponse_Text.lua")
        T.load("ProjectHoomans", "shared", "PNC/ConvoEngine/Dialogue/LocalResponse_Questions_Facts.lua")

        -- Minimal SpeechRealization stub if needed
        PNC.ConvoEngine.SpeechRealization = {
            Apply = function(spec) return spec end,
        }

        -- ConvoSessionService stub to observe optional scene follow-up
        PNC.ConvoEngine.ConvoSessionService = {
            OnWorldKnowledgeFact = function(spec)
                sceneFacts[#sceneFacts + 1] = spec
                return true
            end,
        }

        T.load("ProjectHoomans", "server", "PNC/ConvoEngine/PNC_SemanticSpeechTransport.lua")
        T.load("ProjectHoomans", "server", "PNC/Director/PNC_AbstractScavengeResolver.lua")
        T.load("ProjectHoomans", "server", "PNC/Director/PNC_ScopedWorldEventDirector.lua")
        T.load("ProjectHoomans", "server", "PNC/ConvoEngine/PNC_ChronologyMilestones.lua")
        T.load("ProjectHoomans", "server", "PNC/Needs/PNC_NeedHealthConsequences.lua")
        PNC.GroupNeeds = { Internal = {}, Listeners = {} }
        T.load("ProjectHoomans", "server", "PNC/Needs/GroupNeeds/PNC_GroupNeeds_Listeners.lua")
        T.load("ProjectHoomans", "server", "PNC/Needs/GroupNeeds/PNC_GroupNeeds_State.lua")
        T.load("ProjectHoomans", "server", "PNC/Needs/GroupNeeds/PNC_GroupNeeds_Update.lua")
        PNC.GroupGenerator = { Internal = {} }
        T.load("ProjectHoomans", "server", "PNC/Director/Population/GroupGenerator/PNC_GroupGenerator_Selection.lua")

        local Milestones = PNC.ConvoEngine.ChronologyMilestones
        local EventDirector = PNC.ScopedWorldEventDirector
        local Projection = PNC.ConvoEngine.DispositionProjection
        local Scavenge = PNC.AbstractScavengeResolver
        local GroupNeeds = PNC.GroupNeeds
        local GroupSelection = PNC.GroupGenerator
        local WorldKnowledge = PNC.WorldKnowledge
        local ResolveKnowledge = PNC.ConvoEngine.LocalResponse.Internal.ResolveKnowledgeQuestion

        local function resetAll()
            CoreWKG.Reset({ maxFacts = 64, maxRefs = 32 })
            ScopedWorldEvents.Reset()
            EventDirector.ResetRuntime()
            Milestones.ResetRuntime()
            PNC.ConvoEngine.SpeechTransport.ResetRuntime()
            deliveredBeats = {}
            damageCalls = {}
            sceneFacts = {}
            records = {}
            factions = {}
            groups = {}
            PNC.Registry.Data = records
        end

        -- =========================================================================
        -- 1. Personal chronology milestones fire exactly once without OnTick polling
        -- =========================================================================
        resetAll()
        worldAgeNow = 0
        local npcBrave = {
            id = "npc_brave",
            coreActorID = "actor_brave",
            name = "Alex Mercer",
            alive = true,
            presenceState = "live",
            x = 100, y = 100, z = 0,
            identitySeed = 101,
            survivalStartHours = 0,
            social = {
                personality = {
                    bravery = 0.85,
                    confidence = 0.85,
                    aggression = 0.40,
                    compassion = 0.30,
                    sociability = 0.65,
                    forgiveness = 0.55,
                    materialism = 0.25,
                    loyalty = 0.70,
                },
            },
            health = { current = 100, max = 100, body = { wholeBodyAilments = {} } },
        }
        local npcTimid = {
            id = "npc_timid",
            coreActorID = "actor_timid",
            name = "Sam Vance",
            alive = true,
            presenceState = "live",
            x = 102, y = 100, z = 0,
            identitySeed = 202,
            survivalStartHours = 0,
            social = {
                personality = {
                    bravery = 0.25,
                    confidence = 0.25,
                    aggression = 0.25,
                    compassion = 0.85,
                    sociability = 0.35,
                    forgiveness = 0.65,
                    materialism = 0.85,
                    loyalty = 0.50,
                },
            },
            health = { current = 100, max = 100, body = { wholeBodyAilments = {} } },
        }
        records[npcBrave.id] = npcBrave
        records[npcTimid.id] = npcTimid

        -- Initial eval at 0h: no milestones yet
        local r0 = Milestones.EvaluateActor(npcBrave, 0)
        T.equal(#r0, 0, "no milestones triggered at 0h")

        -- At 720h: first_week (168h) + first_month (720h) trigger once
        worldAgeNow = 720
        local r720 = Milestones.EvaluateActor(npcBrave, 720)
        T.equal(#r720, 2, "first_week and first_month triggered at 720h")
        T.equal(r720[1].milestoneID, "first_week", "first_week triggers first")
        T.equal(r720[2].milestoneID, "first_month", "first_month triggers second")
        T.equal(npcBrave.lastMilestoneHours, 720, "compact watermark updated to 720h")
        T.equal(npcBrave.milestoneCount, 2, "compact milestoneCount updated")
        T.truthy(#deliveredBeats >= 1, "chronology beat delivered via SpeechTransport")
        T.truthy(#sceneFacts >= 1, "first_month scene follow-up triggered")

        -- Re-evaluating at 720h or 800h must NOT re-fire already passed milestones
        local r720Again = Milestones.EvaluateActor(npcBrave, 720)
        T.equal(#r720Again, 0, "first_month never fires twice at same timestamp")
        local r800 = Milestones.EvaluateActor(npcBrave, 800)
        T.equal(#r800, 0, "first_month never fires twice at 800h")

        -- Verify WorldKnowledge fact emitted with provenance = "experienced"
        local braveFactQuery = WorldKnowledge.QueryActorFact(npcBrave, { topic = "first_month" }, 720)
        T.equal(braveFactQuery.epistemicStatus, "known", "milestone fact is known to actor")
        T.equal(braveFactQuery.provenance, "experienced", "milestone fact provenance is experienced")

        -- At 8760h: first_season + first_year trigger once
        worldAgeNow = 8760
        local r8760 = Milestones.EvaluateActor(npcBrave, 8760)
        T.equal(#r8760, 2, "first_season and first_year trigger at 8760h")
        T.equal(r8760[2].milestoneID, "first_year", "first_year triggers at 8760h")
        T.equal(Milestones.EvaluateActor(npcBrave, 8760 + 24) and #Milestones.EvaluateActor(npcBrave, 8760 + 24), 0,
            "first_year never fires twice")

        -- =========================================================================
        -- 2. Two NPCs react differently to same milestone/event; base personality immutable
        -- =========================================================================
        local braveSavedBravery = npcBrave.social.personality.bravery
        local timidSavedBravery = npcTimid.social.personality.bravery

        local timid720 = Milestones.EvaluateActor(npcTimid, 720)
        T.equal(#timid720, 2, "timid NPC triggers milestones at 720h")
        T.truthy(r720[2].demeanorDelta.moraleHope > timid720[2].demeanorDelta.moraleHope,
            "confident/brave NPC gains stronger moraleHope from milestone than timid NPC")

        -- Register active bandit_bonanza and check personality-modulated temporaryDemeanor
        local evRaider = ScopedWorldEvents.Register({
            eventType = "bandit_bonanza",
            scope = "global",
            startsAt = 720,
            endsAt = 780,
            severity = 0.80,
            source = "hoomans-world-event",
            effects = EventDirector.CATALOG.bandit_bonanza.effects,
        }, { nowHours = 720 })
        T.truthy(evRaider, "bandit_bonanza registered")

        local demBrave = EventDirector.ProjectActorDemeanor(npcBrave, 725)
        local demTimid = EventDirector.ProjectActorDemeanor(npcTimid, 725)
        T.truthy(demTimid.vigilanceFear > demBrave.vigilanceFear,
            "timid NPC gets higher vigilanceFear than brave NPC for identical bandit_bonanza")

        local projBrave = Projection.Resolve(npcBrave)
        local projTimid = Projection.Resolve(npcTimid)
        T.truthy(projBrave.effectiveDisposition.bravery > projTimid.effectiveDisposition.bravery,
            "projected effectiveDisposition reflects personality + demeanor")
        T.equal(npcBrave.social.personality.bravery, braveSavedBravery,
            "base social.personality is never mutated on brave NPC")
        T.equal(npcTimid.social.personality.bravery, timidSavedBravery,
            "base social.personality is never mutated on timid NPC")

        -- Bounded PumpBatch across registry
        local evaluatedCount = Milestones.PumpBatch(725, 1)
        T.equal(evaluatedCount, 1, "PumpBatch respects bounded budget=1")

        -- =========================================================================
        -- 3. Deterministic replay & mutual exclusion & non-global policy & active cap
        -- =========================================================================
        resetAll()
        local blockedGlobal, blockedGlobalErr = EventDirector.EvaluateBucket(240, {
            worldSeed = "KnoxSeed-77",
            scope = "global",
            timeBucket = 10,
        })
        T.falsy(blockedGlobal, "synthetic world events cannot run with global scope")
        T.equal(blockedGlobalErr, "synthetic_global_scope_forbidden", "global scope rejection reason")

        local pumpedCount, pumpedEv, pumpedErr = EventDirector.Pump(240, 1)
        T.falsy(pumpedEv, "Pump without non-global scope never generates global synthetic crisis")
        T.equal(pumpedErr, "non_global_scope_required", "Pump fails closed without non-global scope")

        local evA1 = EventDirector.EvaluateBucket(240, {
            worldSeed = "KnoxSeed-77",
            scope = "region",
            scopeID = "region_knox",
            timeBucket = 10,
        })
        T.truthy(evA1, "first deterministic replay produces an event")
        resetAll()
        local evA2 = EventDirector.EvaluateBucket(240, {
            worldSeed = "KnoxSeed-77",
            scope = "region",
            scopeID = "region_knox",
            timeBucket = 10,
        })
        T.truthy(evA2, "second deterministic replay produces an event")
        T.equal(evA1.eventID, evA2.eventID, "same worldSeed+scope+timeBucket yields identical eventID")
        T.equal(evA1.eventType, evA2.eventType, "same worldSeed+scope+timeBucket yields identical eventType")

        -- Different buckets can yield different events
        local seenTypes = {}
        for b = 1, 15 do
            resetAll()
            local evB = EventDirector.EvaluateBucket(b * 24, {
                worldSeed = "KnoxSeed-77",
                scope = "region",
                scopeID = "region_knox",
                timeBucket = b,
            })
            if evB then seenTypes[evB.eventType] = true end
        end
        local distinctCount = 0
        for _ in pairs(seenTypes) do distinctCount = distinctCount + 1 end
        T.truthy(distinctCount >= 2, "different timeBuckets yield different event types")

        -- Mutual exclusion: if food_crisis is active, agricultural_surplus cannot be selected
        resetAll()
        ScopedWorldEvents.Register({
            eventType = "food_crisis",
            scope = "region",
            scopeID = "region_knox",
            startsAt = 0,
            endsAt = 72,
            source = EventDirector.SOURCE,
            effects = EventDirector.CATALOG.food_crisis.effects,
        }, { nowHours = 10 })
        for b = 1, 20 do
            local picked = EventDirector.SelectEventForBucket("KnoxSeed-77", "region", "region_knox", b, { nowHours = 10 })
            T.truthy(not picked or (picked.id ~= "agricultural_surplus" and picked.id ~= "food_crisis"),
                "mutual exclusion blocks agricultural_surplus while food_crisis is active")
        end

        -- Active cap <= 6
        resetAll()
        for i = 1, 10 do
            EventDirector.EvaluateBucket(i * 24, {
                worldSeed = "CapSeed",
                scope = "region",
                scopeID = "region_" .. tostring(i),
                timeBucket = i,
            })
        end
        local activeOwned = ScopedWorldEvents.QueryActive({ source = EventDirector.SOURCE }, 240)
        T.truthy(#activeOwned <= 6, "active world events capped at <= 6")

        -- =========================================================================
        -- 4. Causal simulation hooks: food_crisis -> GroupNeeds + Scavenge + NeedHealthConsequences
        -- =========================================================================
        resetAll()
        worldAgeNow = 100
        local hungryNPC = {
            id = "npc_hungry",
            name = "Hungry Survivor",
            alive = true,
            health = { current = 100, max = 100, body = { wholeBodyAilments = {} } },
        }
        records[hungryNPC.id] = hungryNPC
        factions["fac_mobile"] = {
            id = "fac_mobile",
            name = "Scavengers",
            isMobile = true,
            regionID = "region_west",
            memberIDs = { [hungryNPC.id] = true },
            needs = { hunger = 0.90, thirst = 0.20, fatigue = 0.10, lastUpdateWorldAge = 100 },
        }
        local testGroup = {
            id = "grp_mobile",
            factionId = "fac_mobile",
            regionID = "region_west",
            memberIds = { hungryNPC.id },
            location = { id = "loc_store", x = 100, y = 100, z = 0 },
        }
        groups[testGroup.id] = testGroup
        local testLoc = {
            id = "loc_store",
            regionID = "region_west",
            scavengedLevel = 0,
            resourcePotential = { food = 100, water = 100, ammo = 50, medical = 50, materials = 50 },
        }
        local scavengeAction = { seed = 9999, startedAt = 100 }

        local baseRates = GroupNeeds.GetRates("fac_mobile", 100)
        local baseScavenge = Scavenge.Calculate(testGroup, testLoc, scavengeAction)

        -- Activate food_crisis
        ScopedWorldEvents.Register({
            eventType = "food_crisis",
            scope = "region",
            scopeID = "region_west",
            startsAt = 100,
            endsAt = 172,
            severity = 0.80,
            source = EventDirector.SOURCE,
            effects = EventDirector.CATALOG.food_crisis.effects,
        }, { nowHours = 100 })

        local crisisRates = GroupNeeds.GetRates("fac_mobile", 100)
        local crisisScavenge = Scavenge.Calculate(testGroup, testLoc, scavengeAction)

        T.truthy(crisisRates.hunger > baseRates.hunger,
            "food_crisis increases GroupNeeds hunger rate")
        T.truthy(crisisScavenge.yields.food < baseScavenge.yields.food,
            "food_crisis lowers AbstractScavengeResolver food yield")

        -- Advance GroupNeeds so hunger hits 1.0 and NeedHealthConsequences drives starvation damage naturally
        GroupNeeds.Update("fac_mobile", 20, "crisis_tick", nil, nil, 120)
        T.equal(factions["fac_mobile"].needs.hunger, 1.0, "group hunger reaches 1.0")
        T.truthy(hungryNPC.health.body.wholeBodyAilments.starvation ~= nil,
            "NeedHealthConsequences naturally builds starvation ailment on member")
        T.truthy(#damageCalls > 0 and hungryNPC.health.current < 100,
            "NeedHealthConsequences naturally applies starvation damage without direct kill")

        -- =========================================================================
        -- 5. bandit_bonanza increases LOOTER weight in GroupGenerator_Selection
        -- =========================================================================
        local baseWeights = GroupSelection.GetArchetypeWeights("psector_0_0", 120)
        ScopedWorldEvents.Register({
            eventType = "bandit_bonanza",
            scope = "region",
            scopeID = "region_knox",
            startsAt = 120,
            endsAt = 180,
            severity = 0.80,
            source = EventDirector.SOURCE,
            effects = EventDirector.CATALOG.bandit_bonanza.effects,
        }, { nowHours = 120 })
        local raiderWeights = GroupSelection.GetArchetypeWeights("psector_0_0", 120)
        T.truthy(raiderWeights.LOOTER > baseWeights.LOOTER,
            "bandit_bonanza increases LOOTER weight in GroupGenerator_Selection")

        -- =========================================================================
        -- 6. Expired events stop affecting demeanor and simulation while historical facts remain
        -- =========================================================================
        worldAgeNow = 200
        local pruned = ScopedWorldEvents.PruneExpired(200)
        T.truthy(pruned >= 2, "expired world events pruned on boundary")
        local postRates = GroupNeeds.GetRates("fac_mobile", 200)
        local postScavenge = Scavenge.Calculate(testGroup, testLoc, { seed = 9999, startedAt = 200 })
        local postWeights = GroupSelection.GetArchetypeWeights("psector_0_0", 200)
        T.near(postRates.hunger, baseRates.hunger, 0.0001, "expired food_crisis stops affecting GroupNeeds")
        T.equal(postScavenge.yields.food, baseScavenge.yields.food, "expired food_crisis stops affecting scavenge yield")
        T.near(postWeights.LOOTER, baseWeights.LOOTER, 0.0001, "expired bandit_bonanza stops affecting LOOTER weight")

        -- Check historical WorldKnowledge fact persists even after event expires
        resetAll()
        local evHist, _, histFact = EventDirector.EvaluateBucket(0, {
            worldSeed = "HistSeed",
            scope = "region",
            scopeID = "region_knox",
            timeBucket = 0,
        })
        T.truthy(evHist and histFact, "world event and historical fact created")
        local archivedCount = ScopedWorldEvents.PruneExpired(evHist.endsAt + 10)
        T.equal(archivedCount, 1, "world event expired and removed from active registry")
        local demAfterExpiry = EventDirector.ProjectActorDemeanor(npcBrave, evHist.endsAt + 10)
        T.equal(demAfterExpiry.scarcityAnxiety, 0, "expired event stops affecting demeanor")
        T.equal(demAfterExpiry.vigilanceFear, 0, "expired event stops affecting fear demeanor")
        T.truthy(CoreWKG.Ledger.Get(CoreWKG.LedgerState, histFact.factID) ~= nil,
            "durable historical WorldKnowledge fact remains in ledger after event expires")

        -- =========================================================================
        -- 7. WorldKnowledge epistemic gating: known vs uncertain (rumor) vs unknown
        -- =========================================================================
        resetAll()
        local evCrisis, _, crisisFact = EventDirector.EvaluateBucket(24, {
            worldSeed = "EpistemicSeed",
            scope = "region",
            scopeID = "region_knox",
            timeBucket = 1,
        })
        T.truthy(evCrisis and crisisFact, "world event fact published")

        local alice = { id = "npc_alice", coreActorID = "actor_alice", name = "Alice", alive = true }
        local bob = { id = "npc_bob", coreActorID = "actor_bob", name = "Bob", alive = true }
        local carol = { id = "npc_carol", coreActorID = "actor_carol", name = "Carol", alive = true }
        local dave = { id = "npc_dave", coreActorID = "actor_dave", name = "Dave", alive = true }

        -- Alice directly experiences it; Bob receives public authority notice; Carol hears rumor; Dave knows nothing
        EventDirector.GrantActorEventFact(alice, evCrisis, "experienced", 25)
        WorldKnowledge.AcquirePublicFact(bob, crisisFact.factID, { authorized = true, learnedAt = 25 })
        WorldKnowledge.PropagateConversation(alice, carol, { authorized = true, channel = "conversation", now = 26 })

        local aliceStatus = WorldKnowledge.CheckEpistemicStatus(alice, crisisFact.factID)
        local bobStatus = WorldKnowledge.CheckEpistemicStatus(bob, crisisFact.factID)
        local carolStatus = WorldKnowledge.CheckEpistemicStatus(carol, crisisFact.factID)
        local daveStatus = WorldKnowledge.CheckEpistemicStatus(dave, crisisFact.factID)

        T.equal(aliceStatus, "known", "experienced fact resolves to known")
        T.equal(bobStatus, "known", "public fact resolves to known")
        T.equal(carolStatus, "uncertain", "told rumor resolves to uncertain")
        T.equal(daveStatus, "unknown", "uninformed actor resolves to unknown (no omniscience)")

        -- Dialogue question resolution respects epistemic gating
        local irQuery = {
            subject = "NPC_KNOWLEDGE",
            target = { text = evCrisis.eventType },
            slots = { topic = evCrisis.eventType },
        }
        local ansAlice = ResolveKnowledge(irQuery, {}, { npcRecord = alice })
        local ansCarol = ResolveKnowledge(irQuery, {}, { npcRecord = carol })
        local ansDave = ResolveKnowledge(irQuery, {}, { npcRecord = dave })

        T.equal(ansAlice.templateID, "question.knowledge.known", "Alice answers as known")
        T.equal(ansAlice.uncertainty, "known", "Alice uncertainty is known")
        T.equal(ansCarol.templateID, "question.knowledge.uncertain", "Carol answers with rumor template")
        T.equal(ansCarol.uncertainty, "uncertain", "Carol rumor is not treated as objective truth")
        T.equal(ansDave.templateID, "question.knowledge.unknown", "Dave refuses to fabricate unknown facts")
        T.equal(ansDave.uncertainty, "unknown", "Dave uncertainty is unknown")
    end)

    T.test("core_survivor_world_travel_directory", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = {
            Const = {
                PRESENCE_LIVE = "live",
                PRESENCE_ABSTRACT = "abstract",
                PRESENCE_CORPSE = "corpse",
            },
            Core = {
                IsClientOnly = function() return true end,
            },
            Network = {
                ClientState = {
                    snapshots = {
                        ["supplemental:actor"] = {
                            id = "supplemental:actor",
                            name = "Supplemental Actor",
                            tacticalClass = "neutral",
                            presenceState = "live",
                            alive = true,
                            x = 120,
                            y = 240,
                            z = 0,
                            affiliation = {
                                factionID = "faction:supplemental",
                                role = "member",
                            },
                        },
                    },
                    debugRoster = {},
                },
            },
            NPCIdentityPresentation = {
                GetName = function(snapshot)
                    return snapshot and snapshot.name or "Unknown"
                end,
            },
        }
        package.preload[
            "PNC/Knowledge/PNC_NPCIdentityPresentation"
        ] = function()
            return PNC.NPCIdentityPresentation
        end

        local Directory = T.load(
            "ProjectHoomans",
            "client",
            "PNC/Travel/PNC_TravelDirectory.lua"
        )

        local entries = Directory.ListSupplementalActors(10)
        T.equal(#entries, 1,
            "supplemental actor directory did not return its bounded records")
        local entry = entries[1]
        T.equal(entry.id, "supplemental:actor",
            "supplemental actor identity changed")
        T.equal(entry.name, "Supplemental Actor",
            "supplemental actor name was not retained")
        T.equal(entry.x, 120,
            "supplemental actor position was not retained")
        T.equal(entry.y, 240,
            "supplemental actor position was not retained")
        T.equal(entry.organizationalFaction.id, "faction:supplemental",
            "supplemental actor affiliation was not retained")
    end)

    T.test("core_world_discovery_client_adapter", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local coreCalls = {}
        local currentCoreSnapshot = {
            state = "known",
            playerKey = "character:client-adapter",
            revision = 4,
            lastRadioScanAt = 12,
            radioScanCount = 2,
            serverWorldHour = 30,
            entities = {
                {
                    entityID = "community:one",
                    kind = "community",
                    phase = 2,
                    phaseName = "LOCATED",
                    x = 100,
                    y = 200,
                    z = 0,
                },
                {
                    entityID = "group:one",
                    kind = "group",
                    phase = 3,
                    phaseName = "CONTACTED",
                    x = 300,
                    y = 400,
                    z = 0,
                },
                {
                    entityID = "signal:one",
                    kind = "signal",
                    phase = 1,
                    phaseName = "RUMORED",
                    x = 500,
                    y = 600,
                    z = 0,
                },
            },
        }
        local CoreClient = {
            COMMAND_DISCOVERY_SNAPSHOT =
                "SurvivorWorldDiscoverySnapshot",
            GetDiscoverySnapshot = function()
                return currentCoreSnapshot
            end,
            RequestDiscovery = function()
                coreCalls[#coreCalls + 1] = { action = "snapshot" }
                return true
            end,
            RequestDiscoveryIfDue = function(interval, force)
                coreCalls[#coreCalls + 1] = {
                    action = "snapshot_due",
                    interval = interval,
                    force = force,
                }
                return true
            end,
            DiscoveryAction = function(action, args)
                coreCalls[#coreCalls + 1] = {
                    action = action,
                    args = args,
                }
                return true
            end,
        }
        package.preload[
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldClient"
        ] = function()
            return CoreClient
        end

        local hooks = {}
        Events = {
            OnServerCommand = {
                Add = function(fn)
                    hooks[#hooks + 1] = fn
                end,
            },
        }
        PsychopatzCore = {
            COMMAND_MODULE = "PsychopatzCore",
        }

        local applied
        local adopterCalls = {}
        PNC = {
            Core = {
                DeepCopy = function(value)
                    if type(value) ~= "table" then return value end
                    local output = {}
                    for key, child in pairs(value) do
                        output[key] = PNC.Core.DeepCopy(child)
                    end
                    return output
                end,
            },
            Network = {
                ClientState = {},
            },
            Client = {
                Internal = {
                    ApplyWorldDiscoverySnapshot = function(payload)
                        applied = payload
                        PNC.Network.ClientState.worldDiscovery = payload
                        return true
                    end,
                },
                RequestWorldDiscovery = function(action, options)
                    adopterCalls[#adopterCalls + 1] = {
                        action = action,
                        options = options,
                    }
                    return true, "adopter_transport"
                end,
            },
        }

        local Adapter = T.load(
            "ProjectHoomans",
            "client",
            "PNC/WorldDiscovery/PNC_CoreWorldDiscoveryClientAdapter.lua"
        )
        T.truthy(Adapter.Installed, "client discovery bridge not installed")
        T.truthy(applied, "initial Core snapshot not projected to PNC")
        T.equal(applied.characterUUID, "character:client-adapter",
            "Core player key did not map to PNC character UUID")
        local byID = {}
        for _, entity in ipairs(applied.entities) do
            byID[entity.entityID] = entity
        end
        T.equal(byID["community:one"].kind, "settlement",
            "Core community did not map to PNC settlement")
        T.equal(byID["group:one"].kind, "mobile_group",
            "Core group did not map to PNC mobile group")
        T.equal(byID["signal:one"].kind, "signal",
            "Core signal was lost from compatibility snapshot")

        local ok, reason = PNC.Client.RequestWorldDiscovery(
            "snapshot",
            { intervalMs = 4321 }
        )
        T.truthy(ok, reason)
        T.equal(coreCalls[#coreCalls].action, "snapshot_due",
            "generic snapshot did not use Core transport")
        T.equal(coreCalls[#coreCalls].interval, 4321,
            "generic snapshot refresh interval changed")
        T.equal(#adopterCalls, 0,
            "generic snapshot unexpectedly used PNC adopter transport")

        ok, reason = PNC.Client.RequestWorldDiscovery(
            "debug_discover_all",
            { scope = "groups" }
        )
        T.truthy(ok, reason)
        T.equal(coreCalls[#coreCalls].action, "debug_discover_all",
            "generic debug action did not use Core transport")
        T.equal(coreCalls[#coreCalls].args.scope, "groups",
            "generic debug action payload changed")

        ok, reason = PNC.Client.RequestWorldDiscovery(
            "radio_scan",
            { range = 50 }
        )
        T.truthy(ok, reason)
        T.equal(#adopterCalls, 1,
            "Hoomans radio policy did not remain on adopter transport")
        T.equal(adopterCalls[1].action, "radio_scan",
            "Hoomans action changed during fallback")

        currentCoreSnapshot = {
            state = "known",
            playerKey = "character:client-adapter",
            revision = 5,
            entities = {
                {
                    entityID = "community:two",
                    kind = "community",
                    phase = 3,
                    phaseName = "CONTACTED",
                    x = 700,
                    y = 800,
                    z = 0,
                },
            },
        }
        T.equal(#hooks, 1, "Core discovery server hook not registered")
        hooks[1](
            "PsychopatzCore",
            "SurvivorWorldDiscoverySnapshot",
            currentCoreSnapshot
        )
        T.equal(
            PNC.Network.ClientState.worldDiscovery.revision,
            5,
            "Core server snapshot did not refresh PNC projected state"
        )
        T.equal(
            PNC.Network.ClientState.worldDiscovery.entities[1].entityID,
            "community:two",
            "Core server snapshot content not applied"
        )
    end)

    T.test("core_world_discovery_cutover", function()
        -- uses shared kernel T
        T.addPackagePaths()

        isClient = function() return false end
        isServer = function() return false end

        local roots = {}
        ModData = {
            get = function(key) return roots[key] end,
            getOrCreate = function(key)
                roots[key] = roots[key] or {}
                return roots[key]
            end,
        }
        Events = {
            OnInitGlobalModData = { Add = function() end },
            OnSave = { Add = function() end },
        }
        getGameTime = function()
            return {
                getWorldAgeHours = function() return 25 end,
            }
        end

        PNC = {
            Core = {
                DeepCopy = function(value)
                    if type(value) ~= "table" then return value end
                    local output = {}
                    for key, child in pairs(value) do
                        output[key] = PNC.Core.DeepCopy(child)
                    end
                    return output
                end,
            },
            PlayerCharacters = {
                GetCharacterUUID = function()
                    return "character:cutover"
                end,
            },
        }
        require "PNC/Core/Discovery/PNC_WorldDiscoveryTypes"

        PNC.WorldDiscovery = {
            Internal = {},
            Registry = {
                schemaVersion =
                    PNC.WorldDiscoveryTypes.SCHEMA_VERSION,
                revision = 0,
                players = {},
            },
            Loaded = false,
            Dirty = false,
        }
        require "PNC/WorldDiscovery/PNC_WorldDiscovery_Storage"

        local Types = PNC.WorldDiscoveryTypes
        local World = require
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorld"
        World.RuntimeStore.ResetForTests()
        local core = assert(World.NewRegistry({
            worldSeed = 9191,
        }))
        assert(World.RuntimeStore.Replace(
            core:Snapshot(),
            "cutover_fixture"
        ))
        PNC.CoreSurvivorWorldAuthority = {
            Registry = World.GetRuntimeRegistry(),
            World = World,
        }

        local Adapter = require
            "PNC/WorldDiscovery/PNC_CoreWorldDiscoveryAdapter"

        assert(World.GetRuntimeRegistry():SetDiscovery(Adapter.ToCore({
            schemaVersion = Types.SCHEMA_VERSION,
            revision = 4,
            players = {
                ["character:cutover"] = {
                    revision = 3,
                    lastRadioScanAt = 20,
                    radioScanCount = 2,
                    entities = {
                        settlement = {
                            community_cutover = {
                                entityID = "community_cutover",
                                kind = "settlement",
                                phase = Types.PHASE_LOCATED,
                                source = "visit",
                                discoveredAt = 10,
                                updatedAt = 15,
                                x = 100, y = 200, z = 0,
                                arrivalState = Types.ARRIVAL_SEARCHED,
                                searchedAt = 15,
                                presenceStatus = Types.PRESENCE_ABSENT,
                                factionKnown = true,
                                factionID = "faction_cutover",
                                factionName = "Cutover Faction",
                            },
                        },
                        mobile_group = {
                            group_cutover = {
                                entityID = "group_cutover",
                                kind = "mobile_group",
                                phase = Types.PHASE_RUMORED,
                                source = "radio",
                                discoveredAt = 12,
                                updatedAt = 12,
                                x = 300, y = 400, z = 0,
                                arrivalState = Types.ARRIVAL_UNCHECKED,
                                presenceStatus = Types.PRESENCE_UNKNOWN,
                            },
                        },
                    },
                },
            },
        })))
        assert(World.RuntimeStore.MarkDirty("cutover_seed"))
        assert(World.RuntimeStore.Save())

        local active, reason = Adapter.ActivateCutover()
        T.truthy(active, reason)
        T.truthy(Adapter.Active, "cutover active")
        T.truthy(Adapter.LastCutover and Adapter.LastCutover.accepted,
            "cutover recorded acceptance")
        T.equal(reason, "cutover_active", "canonical cutover activation reason")

        local canonical =
            World.GetRuntimeRegistry():GetDiscovery()
        local player = canonical.players["character:cutover"]
        T.truthy(player, "Core player discovery present")
        T.truthy(player.entities.community.community_cutover,
            "Core community discovery present")
        T.truthy(player.entities.group.group_cutover,
            "Core group discovery present")
        T.equal(
            player.entities.community.community_cutover.phase,
            Types.PHASE_LOCATED,
            "community phase preserved in Core"
        )
        T.equal(
            player.entities.community.community_cutover.searchedAt,
            15,
            "arrival timestamp preserved in Core"
        )
        T.equal(
            roots["PNC_WorldDiscovery_v1"],
            nil,
            "legacy PNC discovery root was not created"
        )
        local CoreSM = require "PsychopatzCore/Storage/PsychopatzStoreManager"
        T.truthy(
            CoreSM.getDiagnostics().commits > 0,
            "Core SurvivorWorld was persisted to ModStorage"
        )

        local alias = PNC.WorldDiscovery.Registry.players
            ["character:cutover"]
        T.truthy(alias.entities.settlement.community_cutover,
            "PNC view rebuilt settlement from Core")
        T.truthy(alias.entities.mobile_group.group_cutover,
            "PNC view rebuilt group from Core")

        -- Core supports discovery kinds the PNC view does not. Saves must preserve
        -- them rather than treating the PNC view as total truth.
        assert(World.Discovery.RegisterEntityProvider(
            "cutover_signal_fixture",
            {
                list = function()
                    return {
                        {
                            entityID = "signal:cutover",
                            kind = "signal",
                            name = "Cutover Signal",
                            position = { x = 450, y = 550, z = 0 },
                        },
                    }
                end,
            }
        ))
        assert(World.Discovery.SetPhase(
            World.GetRuntimeRegistry(),
            "character:cutover",
            "signal",
            "signal:cutover",
            World.Discovery.PHASE_LOCATED,
            "fixture",
            25
        ))

        alias.entities.mobile_group.group_cutover.phase =
            Types.PHASE_CONTACTED
        alias.entities.mobile_group.group_cutover.contactedAt = 26
        PNC.WorldDiscovery.Dirty = true
        local saved, saveReason = PNC.WorldDiscovery.Save()
        T.truthy(saved, saveReason)
        T.equal(
            World.GetRuntimeRegistry():GetDiscovery()
                .players["character:cutover"]
                .entities.group.group_cutover.phase,
            Types.PHASE_CONTACTED,
            "view mutation did not update Core discovery"
        )
        T.equal(
            roots["PNC_WorldDiscovery_v1"],
            nil,
            "view save must not allocate legacy discovery root"
        )
        T.truthy(
            World.GetRuntimeRegistry():GetDiscovery()
                .players["character:cutover"]
                .entities.signal["signal:cutover"],
            "PNC view save erased Core-only signal discovery"
        )

        PNC.WorldDiscovery.Registry = {
            schemaVersion = Types.SCHEMA_VERSION,
            revision = 0,
            players = {},
        }
        PNC.WorldDiscovery.Loaded = false
        assert(PNC.WorldDiscovery.Load())
        T.equal(
            PNC.WorldDiscovery.Registry.players
                ["character:cutover"]
                .entities.mobile_group.group_cutover.phase,
            Types.PHASE_CONTACTED,
            "reload did not rebuild PNC view from Core"
        )
    end)

    T.test("director_debug_model", function()
        -- uses shared kernel T
        local FILE = T.path("ProjectHoomans", "client", "PNC/")

        PNC = {}
        T.load(FILE .. "UI/Director/PNC_DirectorDebugModel.lua")

        local sector = { id = "psector_7_11", active = true, relevant = true,
            discovered = true, nearbyPlayers = 1, survivorCount = 0,
            groupCount = 0, desiredGroups = 5, settlementCount = 0,
            desiredSettlements = 1, candidatePool = 8, pendingGroups = 1,
            pendingSettlements = 1, groupCooldownRemaining = 0,
            settlementCooldownRemaining = 0,
            groupSuppressionReason = "QUEUED",
            settlementSuppressionReason = "QUEUED" }
        local snapshot = {
            metrics = {}, groups = {
                {
                    id = "agroup_mobile",
                    factionId = "faction_mobile",
                    groupType = "LOOTER",
                    mission = "SCAVENGE",
                    state = "TRAVELING",
                    memberIds = { "npc_mobile" },
                    location = { id = "aloc_origin", x = 10, y = 20, z = 0 },
                    targetLocation = { id = "aloc_target" },
                    mobile = {
                        active = true,
                        activity = "traveling_to_settlement",
                        presence = "abstract",
                        travel = {
                            departureDay = 2,
                            startedAt = 48,
                            destination = {
                                kind = "player_colony",
                                baseID = "base_player",
                                locationID = "aloc_target",
                                x = 110,
                                y = 120,
                                z = 0,
                            },
                        },
                    },
                },
            }, locations = {}, jobs = {},
            mobileCounts = {
                road_roaming = 0,
                street_roaming = 0,
                en_route = 1,
                arrival_pending = 0,
            },
            population = {
                metrics = { enabled = true, paused = false, bootstrapPhase = "COMPLETE",
                    players = 1, activeSectors = 1 },
                resolved = {}, sectors = { sector },
                starter = { pending = true, attempts = 1,
                    populationSeed = 12345, worldSeed = "WORLD-SEED",
                    lastRun = { at = 2.75, sectorsQueried = 1, discovered = 8,
                        selectedSectorId = sector.id, queued = true,
                        reason = "queued" } },
                candidateMetrics = { discovered = 8, evaluated = 4, rejected = 1,
                    metaQueries = 1, metaMatched = 20, metaInspected = 20,
                    starterDiscovered = 8 },
                selectedDiscovery = { reason = "META_BUILDINGS_REGISTERED",
                    matched = 20, inspected = 20, found = 8, residential = 7,
                    seed = 555 },
                store = { revision = 12, dirty = true,
                    lastMutationReason = "population_starter_attempt" },
                queue = { { kind = "SETTLEMENT", sectorId = sector.id,
                    priority = 100, attempts = 0, remainingHours = 24,
                    source = "WORLD_POPULATION_BOOTSTRAP" } },
                reservations = {}, candidateEvaluations = {}, history = {}, log = {},
            },
        }

        local sectors = PNC.DirectorDebugModel.SectorItems(snapshot)
        T.truthy(#sectors == 1, "sector list count")
        T.contains(sectors[1].detail, "sites 8", "sector candidate detail")
        local mobileItems = PNC.DirectorDebugModel.GroupItems(snapshot)
        T.contains(mobileItems[1].label, "MOBILE / LOOTER",
            "mobile group list label")
        T.contains(mobileItems[1].detail, "EN ROUTE",
            "mobile group lifecycle detail")
        local rows = PNC.DirectorDebugModel.DetailRows(snapshot, nil, nil, sector,
            true, nil)
        local output = {}
        for _, item in ipairs(rows) do
            output[#output + 1] = item.label .. "=" .. item.value
        end
        local formatted = table.concat(output, "\n")
        T.contains(formatted, "WORLD-SEED / 12345", "world seed row")
        T.contains(formatted, "META_BUILDINGS_REGISTERED", "discovery row")
        T.contains(formatted, "en_route=1", "mobile aggregate row")
        T.contains(formatted, "priority=100.00", "starter queue row")
        T.contains(formatted, "population_starter_attempt", "persistence row")
        local mobileRows = PNC.DirectorDebugModel.DetailRows(
            snapshot, snapshot.groups[1], nil, nil, true, nil)
        local mobileOutput = {}
        for _, item in ipairs(mobileRows) do
            mobileOutput[#mobileOutput + 1] = item.label .. "=" .. item.value
        end
        T.contains(table.concat(mobileOutput, "\n"),
            "Mobile destination=player_colony / base_player",
            "mobile destination detail")
    end)

    T.test("engine_path_planner", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "shared" } })

        local FILE = T.path("ProjectHoomans", "shared", "PNC/Core/")
            .. "Pathing/PNC_EnginePathPlanner.lua"
        local PLANNER_ROOT = T.path("ProjectHoomans", "shared", "PNC/Core/")
            .. "Pathing/PNC_EnginePathPlanner/"
        local CONTEXT_FILE =
            T.path("ProjectHoomans", "shared", "PNC/Core/")
            .. "Pathing/PNC_EnginePathPlanner_Context.lua"
        local CONTEXT_ROOT = T.path("ProjectHoomans", "shared", "PNC/Core/")
            .. "Pathing/PNC_EnginePathPlanner_Context/"
        local MOTION_FILE =
            T.path("ProjectHoomans", "shared", "PNC/Core/")
            .. "Pathing/PNC_PathService/PNC_PathService_Motion.lua"
        local MOTION_PUMP_FILE =
            T.path("ProjectHoomans", "shared", "PNC/Core/")
            .. "Pathing/PNC_PathService/Motion/PNC_PathService_MotionPump.lua"
        local MOTION_NATIVE_FILE =
            T.path("ProjectHoomans", "shared", "PNC/Core/")
            .. "Pathing/PNC_PathService/Motion/PNC_PathService_MotionNative.lua"
        local MOTION_NATIVE_PROGRESS_FILE =
            T.path("ProjectHoomans", "shared", "PNC/Core/")
            .. "Pathing/PNC_PathService/Motion/PNC_PathService_MotionNativeProgress.lua"
        local BODY_CONTROL_FILE =
            T.path("ProjectHoomans", "shared", "PNC/Core/")
            .. "Pathing/PNC_LiveBodyControl.lua"
        local BODY_CONTROL_EVENTS_FILE =
            T.path("ProjectHoomans", "shared", "PNC/Core/")
            .. "Pathing/PNC_LiveBodyControl/PNC_LiveBodyControl_Events.lua"
        local SERVER_FILE =
            T.path("ProjectHoomans", "server", "PNC/")
            .. "Server/PNC_Server.lua"

        local now = 5000
        local outside = {}
        local inside = {}
        local outsideSquare = {
            getBuilding = function() return nil end,
            getRoom = function() return nil end,
        }
        local insideSquare = {
            getBuilding = function() return inside end,
            getRoom = function() return inside end,
        }
        local squares = {
            ["0:0"] = outsideSquare,
            ["5:0"] = insideSquare,
        }

        getCell = function()
            return {
                getGridSquare = function(_, x, y)
                    return squares[tostring(x) .. ":" .. tostring(y)]
                end,
            }
        end

        getNumClassFields = function()
            error("debug-only reflection must not be used")
        end
        getClassField = getNumClassFields
        getClassFieldVal = getNumClassFields

        PNC = {
            Core = {
                Now = function() return now end,
            },
            Const = {
                ENGINE_PATH_REQUEST_BUDGET_WINDOW_MS = 100,
                ENGINE_PATH_REQUEST_BUDGET_PER_WINDOW = 1,
                ENGINE_PATH_REQUEST_TIMEOUT_MS = 2500,
                ENGINE_PATH_ROUTE_TIMEOUT_MS = 15000,
                ENGINE_PATH_REPLAN_MS = 1000,
                ENGINE_PATH_TARGET_REPLAN_DISTANCE = 1.5,
                ENGINE_PATH_MIN_ROUTE_DISTANCE = 1.0,
            },
        }
        BehaviorResult = {
            Working = "Working",
            Failed = "Failed",
            Succeeded = "Succeeded",
        }

        T.load(CONTEXT_FILE)
        T.load(FILE)

        local requestCount = 0
        local wrapperRequestCount = 0
        local cancelCount = 0
        local resetCount = 0
        local updateCount = 0
        local nextResult = BehaviorResult.Working
        local nextActionState = nil
        local body
        local selectedPath = {}
        local publishPath = false
        local serverMode = false
        isServer = function() return serverMode end
        ZombieIdleState = {
            instance = function()
                return { name = "idle" }
            end,
        }
        local behavior = {
            pathToLocation = function(self, x, y, z)
                self.target = { x = x, y = y, z = z }
                -- The real Behavior2 request can leave the legacy WalkTowardState
                -- active while it publishes path2. The planner must reclaim it in
                -- the same request frame, but not before path2 exists.
                if publishPath then body.path2 = selectedPath end
                body.actionState = "walktoward"
                requestCount = requestCount + 1
            end,
            update = function()
                updateCount = updateCount + 1
                if nextActionState then
                    body.actionState = nextActionState
                    nextActionState = nil
                end
                return nextResult
            end,
            cancel = function() cancelCount = cancelCount + 1 end,
            reset = function() resetCount = resetCount + 1 end,
        }
        local forwardDirection = {
            getX = function() return 1 end,
            getY = function() return 0 end,
        }
        body = {
            x = 0.5,
            y = 0.5,
            z = 0,
            square = outsideSquare,
            path2 = nil,
            useless = true,
            getX = function(self) return self.x end,
            getY = function(self) return self.y end,
            getZ = function(self) return self.z end,
            getSquare = function(self) return self.square end,
            getForwardDirection = function() return forwardDirection end,
            getPathFindBehavior2 = function() return behavior end,
            getPath2 = function(self) return self.path2 end,
            setPath2 = function(self, path) self.path2 = path end,
            pathToLocationF = function(self, x, y, z)
                wrapperRequestCount = wrapperRequestCount + 1
                self.actionState = "pathfind"
            end,
            getActionStateName = function(self)
                return self.actionState or "idle"
            end,
            changeState = function(self, state)
                self.actionState = state and state.name or "idle"
            end,
            isUseless = function(self) return self.useless end,
            setUseless = function(self, value) self.useless = value == true end,
            isCollidedWithDoor = function(self)
                return self.collidedWithDoor == true
            end,
            isCollidedThisFrame = function(self)
                return self.collidedThisFrame == true
            end,
            isCollided = function(self) return self.collided == true end,
        }
        local record = {
            runtime = {
                pathing = { phase = "requested" },
            },
        }
        local target = {
            x = 5.5,
            y = 0.5,
            z = 0,
            mode = "walk",
            stopDistance = 0.65,
        }

        local function pathSquare(x, y)
            return {
                getX = function() return x end,
                getY = function() return y end,
                getZ = function() return 0 end,
            }
        end
        local pathSquare0 = pathSquare(0, 10)
        local pathSquare1 = pathSquare(1, 10)
        local pathSquare2 = pathSquare(2, 10)
        squares["0:10"] = pathSquare0
        squares["1:10"] = pathSquare1
        squares["2:10"] = pathSquare2
        local pathFence = {}
        local pathBody = {
            getX = function() return 0.5 end,
            getY = function() return 10.5 end,
            getZ = function() return 0 end,
            getSquare = function() return pathSquare0 end,
            getForwardDirection = function() return forwardDirection end,
            getPath2 = function() return selectedPath end,
        }
        PNC.TraversalQuery = {
            GetPassageBetween = function() return nil end,
            GetFenceBetween = function(from, to)
                if from == pathSquare0 and to == pathSquare1 then
                    return pathFence, false
                end
                return nil, false
            end,
        }
        local passageNavigation = { requestX = 3.5, requestY = 10.5 }
        local upcomingPassage =
            PNC.EnginePathPlanner.Internal.GetUpcomingPathPassage(
                pathBody,
                passageNavigation
            )
        T.truthy(upcomingPassage and upcomingPassage.object == pathFence,
            "native approach did not expose its immediate fence edge")
        local passageRecord = { runtime = { pathing = {} } }
        T.truthy(PNC.EnginePathPlanner.Internal.StageUpcomingPathPassage(
                passageRecord,
                pathBody,
                passageNavigation
            ),
            "nearby native fence edge did not transfer to scripted ownership")
        T.truthy(passageRecord.runtime.pathing.blockedStepReason
                == "native_path_fence",
            "native fence handoff lost its exact blocked edge")
        PNC.TraversalQuery = nil

        -- A route can be available immediately after pathToLocation(). Intercept its
        -- obstacle before the first Behavior2 update; otherwise Java may enter the
        -- unsafe vanilla fence state before Lua regains control.
        local preUpdateCount = 0
        local preHandoffCount = 0
        local preBody
        local preBehavior = {
            pathToLocation = function()
                preBody.path2 = selectedPath
            end,
            update = function()
                preUpdateCount = preUpdateCount + 1
                return BehaviorResult.Working
            end,
            cancel = function() end,
            reset = function() end,
        }
        preBody = {
            x = 0.5,
            y = 10.5,
            z = 0,
            square = pathSquare0,
            useless = true,
            getX = body.getX,
            getY = body.getY,
            getZ = body.getZ,
            getSquare = body.getSquare,
            getForwardDirection = body.getForwardDirection,
            getPath2 = body.getPath2,
            setPath2 = body.setPath2,
            getPathFindBehavior2 = function() return preBehavior end,
            getActionStateName = function() return "idle" end,
            isUseless = body.isUseless,
            setUseless = body.setUseless,
        }
        local preRecord = {
            runtime = { pathing = { phase = "active" } },
        }
        PNC.TraversalQuery = {
            GetPassageBetween = function() return nil end,
            GetFenceBetween = function(from, to)
                if from == pathSquare0 and to == pathSquare1 then
                    return pathFence, false
                end
                return nil, false
            end,
        }
        PNC.PathService = {
            AdvanceScriptedPassage = function()
                preHandoffCount = preHandoffCount + 1
                return true, "fence_climb"
            end,
        }
        now = now + 200
        PNC.EnginePathPlanner.GetSteeringTarget(preRecord, preBody, {
            x = 3.5,
            y = 10.5,
            z = 0,
            stopDistance = 0.5,
        })
        T.truthy(preHandoffCount == 1,
            "upcoming native fence was not handed off before Behavior2 update")
        T.truthy(preUpdateCount == 0,
            "Behavior2 entered an obstacle before scripted traversal handoff")
        PNC.PathService = nil
        PNC.TraversalQuery = nil
        now = now + 200

        local steering = PNC.EnginePathPlanner.GetSteeringTarget(
            record,
            body,
            target
        )
        T.truthy(steering == target, "waiting move lane changed the target")
        T.truthy(requestCount == 0, "path was requested before move lane startup")

        record.runtime.pathing.phase = "active"
        steering = PNC.EnginePathPlanner.GetSteeringTarget(record, body, target)
        T.truthy(steering == target, "pending native request changed the target")
        T.truthy(requestCount == 1, "building transition did not request native path")
        T.equal(body.actionState, "idle",
            "native request releases stale WalkTowardState so Behavior2 owns movement")
        T.truthy(updateCount == 0,
            "Bandits-style request advanced PathFindBehavior2 during startup")
        T.truthy(wrapperRequestCount == 0,
            "single-player request entered the character PathFindState wrapper")

        PNC.EnginePathPlanner.GetSteeringTarget(record, body, target)
        T.truthy(requestCount == 1, "pending request was submitted twice")
        local handled
        local state
        local cancelsAfterStart = cancelCount
        local resetsAfterStart = resetCount
        handled, state = PNC.EnginePathPlanner.Pump(
            record,
            body
        )
        T.truthy(not handled and state == "native_waiting_for_zombie_update",
            "scheduled observer advanced the single-player native lane")
        T.truthy(updateCount == 0,
            "scheduled observer double-pumped PathFindBehavior2")
        T.truthy(body.useless == true,
            "single-player Behavior2 route exposed the body to IsoZombie.update")
        T.truthy(cancelCount == cancelsAfterStart
            and resetCount == resetsAfterStart,
            "working native path was cancelled or reset")

        body.actionState = "turnalerted"
        T.equal(
            PNC.EnginePathPlanner.Internal.EnsureNativeMovementOwner(body),
            false,
            "native owner claimed the removed turn-alerted action"
        )
        T.equal(body.actionState, "turnalerted",
            "native owner changed the vanilla turn-alerted state")
        body.actionState = "idle"

        body.actionState = "walktoward"
        body.path2 = nil
        T.equal(
            PNC.EnginePathPlanner.Internal.EnsureNativeMovementOwner(body),
            false,
            "native owner cleared follow before a native route was published"
        )
        T.equal(body.actionState, "walktoward",
            "native owner changed follow while path2 was unavailable")
        body.path2 = selectedPath
        T.equal(
            PNC.EnginePathPlanner.Internal.EnsureNativeMovementOwner(body),
            true,
            "native owner did not release stale WalkTowardState after path2 publish"
        )
        T.equal(body.actionState, "idle",
            "native owner did not release the published native route state")

        local suppressedCount = 0
        PNC.LiveBodyControl = {
            IsSuppressedActionState = function(actionState)
                return actionState == "turnalerted" or actionState == "pathfind"
            end,
            SuppressZombieState = function(suppressedBody)
                suppressedCount = suppressedCount + 1
                suppressedBody.actionState = "idle"
                suppressedBody:setUseless(true)
            end,
        }
        body.path2 = nil
        body.actionState = "pathfind"
        nextActionState = "pathfind"
        now = now + 16
        handled, state = PNC.EnginePathPlanner.Pump(
            record,
            body,
            "zombie_update"
        )
        T.truthy(handled, "native route did not survive path startup")
        T.equal(suppressedCount, 0,
            "native planner reset path startup before a route was published")
        T.equal(body.actionState, "pathfind",
            "native planner changed the vanilla startup state without path2")

        body.path2 = selectedPath
        body.actionState = "pathfind"
        now = now + 16
        handled, state = PNC.EnginePathPlanner.Pump(
            record,
            body,
            "zombie_update"
        )
        T.truthy(handled, "native route did not survive a published path")
        T.equal(suppressedCount, 1,
            "native planner did not repair the published pathfind conflict")
        T.equal(body.actionState, "idle",
            "published pathfind conflict was not released")

        suppressedCount = 0
        body.actionState = "turnalerted"
        nextActionState = "turnalerted"
        now = now + 16
        handled, state = PNC.EnginePathPlanner.Pump(
            record,
            body,
            "zombie_update"
        )
        T.truthy(handled, "native route did not survive a suppressed state")
        T.equal(body.actionState, "turnalerted",
            "native planner changed the removed turn-alerted state")
        T.equal(suppressedCount, 0,
            "native planner still suppressed the removed turn-alerted state")

        now = now + 1000
        local movedTarget = {
            x = 7.1,
            y = target.y,
            z = target.z,
            mode = target.mode,
            stopDistance = target.stopDistance,
        }
        -- Replanning can encounter a stale vanilla WalkTowardState after a previous
        -- task or animation update. The native owner must release it before Behavior2
        -- can publish path2 again.
        body.actionState = "walktoward"
        publishPath = true
        local requestsBeforeMovingReplan = requestCount
        PNC.EnginePathPlanner.GetSteeringTarget(
            record,
            body,
            movedTarget
        )
        T.truthy(requestCount == requestsBeforeMovingReplan + 1,
            "moving target did not trigger a bounded native replan")
        T.equal(body.actionState, "idle",
            "native replan left the vanilla WalkTowardState active")

        body.x = movedTarget.x
        body.y = movedTarget.y
        handled, state = PNC.EnginePathPlanner.Pump(
            record,
            body,
            "zombie_update"
        )
        T.truthy(handled and state == "engine_path_succeeded",
            "native path success was not consumed")
        T.truthy(cancelCount >= 2 and resetCount >= 2,
            "native behavior was not released after success")
        T.truthy(not record.runtime.localNavigation.nativeActive,
            "native movement ownership was not released")
        publishPath = false
        body.x = 0.5
        body.y = 0.5
        body.actionState = "idle"

        now = now + 2000
        nextResult = BehaviorResult.Working
        PNC.EnginePathPlanner.GetSteeringTarget(record, body, target)
        body.actionState = "idle"
        now = now + 2500
        handled, state = PNC.EnginePathPlanner.Pump(
            record,
            body,
            "zombie_update"
        )
        T.truthy(handled and state == "engine_path_timeout",
            "engine path-state exit did not release movement ownership")

        now = now + 2000
        nextResult = BehaviorResult.Working
        PNC.EnginePathPlanner.GetSteeringTarget(record, body, target)
        local updatesBeforeTimeout = updateCount
        now = now + 15000
        record.runtime.localNavigation.lastBehaviorUpdateAt = now
        handled, state = PNC.EnginePathPlanner.Pump(
            record,
            body,
            "zombie_update"
        )
        T.truthy(handled and state == "engine_path_timeout",
            "non-progressing native route did not time out")
        T.truthy(updateCount == updatesBeforeTimeout,
            "timed-out native path was updated again")

        local directRecord = { runtime = {} }
        local directBody = {
            x = 0.5,
            y = 0.5,
            z = 0,
            square = outsideSquare,
            getX = body.getX,
            getY = body.getY,
            getZ = body.getZ,
            getSquare = body.getSquare,
            getPathFindBehavior2 = body.getPathFindBehavior2,
            pathToLocationF = body.pathToLocationF,
            getPath2 = function() return nil end,
            setPath2 = function() end,
        }
        squares["3:0"] = outsideSquare
        now = now + 200
        local directTarget = { x = 3.5, y = 0.5, z = 0 }
        steering = PNC.EnginePathPlanner.GetSteeringTarget(
            directRecord,
            directBody,
            directTarget
        )
        T.truthy(steering == directTarget, "open-ground target changed")
        T.truthy(
            directRecord.runtime.localNavigation.lastPlanReason
                == "native_waiting_for_move_lane",
            "open-ground native route did not wait for lane startup"
        )
        directRecord.runtime.pathing = { phase = "active" }
        local requestsBeforeOpenRoute = requestCount
        PNC.EnginePathPlanner.GetSteeringTarget(
            directRecord,
            directBody,
            directTarget
        )
        T.truthy(requestCount == requestsBeforeOpenRoute + 1,
            "meaningful open-ground movement did not use native pathing")

        local unsafeRequestCount = requestCount
        local unsafeBody = {
            x = 0.5,
            y = 0.5,
            z = 0,
            square = outsideSquare,
            getX = body.getX,
            getY = body.getY,
            getZ = body.getZ,
            getSquare = body.getSquare,
            getPathFindBehavior2 = body.getPathFindBehavior2,
            getPath2 = body.getPath2,
            setPath2 = body.setPath2,
            pathToLocationF = body.pathToLocationF,
            getActionStateName = body.getActionStateName,
            getBodyDamage = function() return nil end,
        }
        local unsafeRecord = {
            runtime = { pathing = { phase = "active" } },
        }
        now = now + 200
        PNC.EnginePathPlanner.GetSteeringTarget(
            unsafeRecord,
            unsafeBody,
            directTarget
        )
        T.truthy(requestCount == unsafeRequestCount + 1,
            "body without BodyDamage did not enter native pathing")
        T.truthy(unsafeRecord.runtime.localNavigation.controllerMode
                == "behavior2_move",
            "single-player body did not select Bandits Move ownership")

        local closeRecord = {
            runtime = {
                pathing = { phase = "active" },
            },
        }
        local closeTarget = {
            x = 1.2,
            y = 0.5,
            z = 0,
            stopDistance = 0.3,
        }
        local requestsBeforeCloseAdjustment = requestCount
        now = now + 200
        PNC.EnginePathPlanner.GetSteeringTarget(
            closeRecord,
            directBody,
            closeTarget
        )
        T.truthy(requestCount == requestsBeforeCloseAdjustment + 1,
            "sub-tile adjustment did not stay on native movement")

        local plannerSource = T.read(FILE)
            .. T.read(CONTEXT_FILE)
            .. T.read(CONTEXT_ROOT .. "PNC_EnginePathPlanner_Context_State.lua")
            .. T.read(CONTEXT_ROOT .. "PNC_EnginePathPlanner_Context_Passage.lua")
            .. T.read(CONTEXT_ROOT .. "PNC_EnginePathPlanner_Context_NativeState.lua")
            .. T.read(CONTEXT_ROOT .. "PNC_EnginePathPlanner_Context_AuthorityLease.lua")
            .. T.read(CONTEXT_ROOT .. "PNC_EnginePathPlanner_Context_RequestCleanup.lua")
            .. T.read(CONTEXT_ROOT .. "PNC_EnginePathPlanner_Context_RoutePolicy.lua")
            .. T.read(PLANNER_ROOT .. "PNC_EnginePathPlanner_Passage.lua")
            .. T.read(PLANNER_ROOT .. "PNC_EnginePathPlanner_Request.lua")
            .. T.read(PLANNER_ROOT .. "PNC_EnginePathPlanner_Steering.lua")
            .. T.read(PLANNER_ROOT .. "PNC_EnginePathPlanner_PumpTraversal.lua")
            .. T.read(PLANNER_ROOT .. "PNC_EnginePathPlanner_PumpProgress.lua")
            .. T.read(PLANNER_ROOT .. "PNC_EnginePathPlanner_Pump.lua")
            .. T.read(PLANNER_ROOT .. "PNC_EnginePathPlanner_Frames.lua")
            .. T.read(PLANNER_ROOT .. "PNC_EnginePathPlanner_Lifecycle.lua")
        T.truthy(not string.find(plannerSource, "pcall", 1, true),
            "native planner must not hide path errors with pcall")
        T.truthy(not string.find(plannerSource, "getClassField", 1, true),
            "native planner depends on debug-only Java reflection")
        T.truthy(not string.find(plannerSource, "not path.size", 1, true)
                and not string.find(plannerSource, "not path.getNode", 1, true),
            "native planner probes Java Path methods as Lua table fields")
        T.truthy(not string.find(plannerSource, "path:size", 1, true)
                and not string.find(plannerSource, "path:crossesSquare", 1, true)
                and not string.find(plannerSource, "path:getNode", 1, true),
            "native planner calls opaque zombie.pathfind.Path userdata")
        T.truthy(string.find(plannerSource, "behavior:update(", 1, true),
            "single-player planner does not use Bandits PathFindBehavior2 Move")
        local pumpSource = T.read(MOTION_PUMP_FILE)
        local nativeSource = T.read(MOTION_NATIVE_FILE)
        local nativeProgressSource = T.read(MOTION_NATIVE_PROGRESS_FILE)
        local motionSource = T.read(MOTION_FILE)
            .. pumpSource .. nativeSource .. nativeProgressSource
        T.truthy(string.find(motionSource, "combat_attack_lease", 1, true),
            "combat attack lease does not cancel native movement")
        local nativePumpAt = T.truthy(string.find(
            pumpSource,
            "Internal.updateNativeMove",
            1,
            true
        ))
        local scriptedPassageAt = T.truthy(string.find(
            pumpSource,
            "ownsScriptedPassage",
            1,
            true
        ))
        local fakePumpAt = T.truthy(string.find(
            pumpSource,
            "Internal.updateActiveMove",
            nativePumpAt + 1,
            true
        ))
        T.truthy(scriptedPassageAt < nativePumpAt,
            "native path can reacquire ownership before scripted traversal")
        T.truthy(nativePumpAt < fakePumpAt,
            "ordinary fake locomotion runs before native path ownership")
        T.truthy(string.find(pumpSource, "engine_path_waiting", 1, true),
            "deferred native lane can still fall through to fake locomotion")
        T.truthy(string.find(nativeProgressSource,
                "Internal.MotionHints.Remember", 1, true),
            "native movement does not publish interpolation hints")
        T.truthy(string.find(nativeSource,
                "Internal.refreshResolvedLocomotion", 1, true),
            "native movement does not refresh locomotion animation")
        local bodyControlSource = T.read(BODY_CONTROL_FILE)
            .. T.read(BODY_CONTROL_EVENTS_FILE)
        T.truthy(string.find(
                bodyControlSource,
                "PNC.EnginePathPlanner.PumpFrame(record, zombie)",
                1,
                true
            ),
            "native route following is not coupled to OnZombieUpdate")

        PNC.Core.IsAuthority = function() return false end
        local updatesBeforeClientFrame = updateCount
        handled, state = PNC.EnginePathPlanner.PumpFrame(record, body)
        T.truthy(not handled and state == "client_replica",
            "client replica was allowed to own native path movement")
        T.truthy(updateCount == updatesBeforeClientFrame,
            "client replica advanced the authoritative native path")

        PNC.Core.IsAuthority = function() return true end
        now = now + 2000
        record.runtime.pathing.phase = "active"
        nextResult = BehaviorResult.Working
        local nativeFrameProgressCalls = 0
        PNC.PathService = {
            Internal = {
                recordNativeMove = function(_, _, _, _, _, _, nativeState)
                    nativeFrameProgressCalls = nativeFrameProgressCalls + 1
                    return true, nativeState
                end,
            },
        }
        PNC.EnginePathPlanner.GetSteeringTarget(record, body, target)
        local updatesBeforeFrame = updateCount
        now = now + 16
        handled, state = PNC.EnginePathPlanner.PumpFrame(record, body)
        T.truthy(handled and state == "native_behavior_pending",
            "authoritative frame lost Bandits-style native movement")
        T.truthy(updateCount == updatesBeforeFrame + 1,
            "zombie frame did not advance PathFindBehavior2 exactly once")
        T.equal(nativeFrameProgressCalls, 1,
            "authoritative frame did not record native progress after its single pump")
        local collisionHandoffCount = 0
        PNC.PathService = {
            AdvanceScriptedPassage = function()
                collisionHandoffCount = collisionHandoffCount + 1
                return true, "fence_climb"
            end,
        }
        body.collidedThisFrame = true
        local updatesBeforeCollision = updateCount
        now = now + 16
        handled, state = PNC.EnginePathPlanner.PumpFrame(record, body)
        T.truthy(handled and state == "fence_climb",
            "native collision was not handed to scripted traversal")
        T.truthy(collisionHandoffCount == 1,
            "native collision did not pump the path service exactly once")
        T.truthy(updateCount == updatesBeforeCollision,
            "Behavior2 advanced after collision instead of yielding traversal")
        body.collidedThisFrame = false
        PNC.PathService = nil
        local updatesAfterFrame = updateCount
        handled, state = PNC.EnginePathPlanner.Pump(record, body)
        T.truthy(not handled and state == "native_waiting_for_zombie_update",
            "scheduled observer advanced the single-player native lane")
        T.truthy(updateCount == updatesAfterFrame,
            "observer pump manually advanced PathFindBehavior2")

        nextResult = BehaviorResult.Failed
        now = now + 16
        PNC.PathService = {
            Internal = {
                recordNativeMove = function(_, _, _, _, _, _, nativeState)
                    nativeFrameProgressCalls = nativeFrameProgressCalls + 1
                    return true, nativeState
                end,
            },
        }
        local originalHandoff =
            PNC.EnginePathPlanner.Internal.HandoffUpcomingPassage
        local failedRouteHandoffCalls = 0
        PNC.EnginePathPlanner.Internal.HandoffUpcomingPassage = function()
            failedRouteHandoffCalls = failedRouteHandoffCalls + 1
            -- The first call is the normal pre-update probe. The second call is the
            -- regression path: a terminal Behavior2 failure must still yield to
            -- scripted passage ownership before the native request is released.
            if failedRouteHandoffCalls == 1 then
                return false, nil
            end
            record.runtime.localNavigation.nativeActive = false
            return true, "native_passage_handoff"
        end
        handled, state = PNC.EnginePathPlanner.PumpFrame(record, body)
        T.truthy(handled and state == "native_passage_handoff",
            "native failure did not yield to scripted passage ownership")
        T.truthy(not record.runtime.localNavigation.nativeActive,
            "passage handoff retained native movement ownership")
        T.truthy(body.useless == true,
            "passage handoff did not restore managed-body safety")
        T.equal(nativeFrameProgressCalls, 1,
            "passage handoff incorrectly ran native progress twice")
        T.equal(failedRouteHandoffCalls, 2,
            "terminal native result skipped the failure-time passage probe")
        PNC.EnginePathPlanner.Internal.HandoffUpcomingPassage = originalHandoff

        serverMode = true
        now = now + 2000
        nextResult = BehaviorResult.Working
        local characterRequestCount = 0
        local serverBody = {
            x = 0.5,
            y = 0.5,
            z = 0,
            square = outsideSquare,
            path2 = nil,
            useless = true,
            getX = body.getX,
            getY = body.getY,
            getZ = body.getZ,
            getSquare = body.getSquare,
            getPathFindBehavior2 = body.getPathFindBehavior2,
            getPath2 = body.getPath2,
            setPath2 = body.setPath2,
            getActionStateName = body.getActionStateName,
            isUseless = body.isUseless,
            setUseless = body.setUseless,
            pathToLocationF = function(self, x, y, z)
                characterRequestCount = characterRequestCount + 1
                behavior:pathToLocationF(x, y, z)
            end,
        }
        local serverRecord = {
            runtime = {
                pathing = { phase = "active" },
            },
        }
        -- Exhaust the SP A* budget deliberately. MP authority only publishes a goal,
        -- so this must not defer client-native ownership or expose fake locomotion.
        PNC.EnginePathPlanner.RequestBudget.windowStartedAt = now
        PNC.EnginePathPlanner.RequestBudget.used =
            PNC.Const.ENGINE_PATH_REQUEST_BUDGET_PER_WINDOW
        PNC.EnginePathPlanner.GetSteeringTarget(
            serverRecord,
            serverBody,
            target
        )
        T.truthy(characterRequestCount == 0,
            "dedicated server started a competing native path controller")
        T.truthy(serverBody.useless == false,
            "multiplayer native route did not retain its movement lease")
        T.truthy(serverRecord.runtime.localNavigation.serverMovementLease == true,
            "multiplayer native movement lease was not recorded")
        T.truthy(serverRecord.runtime.localNavigation.clientDelegated == true,
            "multiplayer path goal was deferred by the SP request budget")
        T.truthy(serverRecord.runtime.localNavigation.requestX == target.x
                and serverRecord.runtime.localNavigation.requestY == target.y,
            "delegated multiplayer path lost its target")
        local updatesBeforeServerFrame = updateCount
        T.truthy(PNC.EnginePathPlanner.PumpServerFrame() == 1,
            "server tick did not find the active native route")
        T.truthy(updateCount == updatesBeforeServerFrame,
            "server tick advanced the client-owned PathFindBehavior2")
        PNC.EnginePathPlanner.PumpFrame(serverRecord, serverBody)
        T.truthy(serverBody.useless == false,
            "multiplayer frame pump dropped the active movement lease")
        now = now + 16
        nextResult = BehaviorResult.Succeeded
        handled, state =
            PNC.EnginePathPlanner.PumpFrame(serverRecord, serverBody)
        T.truthy(handled and state == "client_native_moving",
            "server did not remain an observer of delegated movement")
        T.truthy(serverBody.useless == false,
            "multiplayer body became useless during delegated movement")
        PNC.EnginePathPlanner.Clear(serverRecord, serverBody)
        T.truthy(
            serverRecord.runtime.localNavigation == nil,
            "cleared multiplayer route retained navigation state"
        )
        T.truthy(PNC.EnginePathPlanner.PumpServerFrame() == 0,
            "cleared delegated route remained in the active server set")
        serverMode = false

        local routeRepairWarning
        local passageInternal = {
            updateTraversalAction = function(_, _, lane)
                lane.traversalAction = nil
                lane.lastTraversalFinishReason = "hard_timeout"
                return false, "completed"
            end,
            logMoveWarning = function(_, _, _, event, reason, detail)
                routeRepairWarning = {
                    event = event,
                    reason = reason,
                    detail = detail,
                }
            end,
            logMoveDebug = function() end,
            describeGoal = function() return "test_goal" end,
        }
        PNC.PathService = { Internal = passageInternal }
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Pathing/PNC_PathService/Motion/PNC_PathService_MotionPassage.lua"
        )

        -- A timed-out scripted traversal invalidates the old native route. If the
        -- request budget is exhausted, steering must defer safely and reissue once the
        -- bounded budget window expires.
        body.x = 0.5
        body.y = 0.5
        body.z = 0
        body.square = outsideSquare
        body.path2 = selectedPath
        body.actionState = "idle"
        local repairedNavigation = {
            provider = "engine_path",
            body = body,
            nativeActive = true,
            requestPending = true,
            requestRevision = 8,
            plannedAt = now - 1000,
            requestStartedAt = now - 1000,
            requestX = body:getX(),
            requestY = body:getY(),
            requestZ = body:getZ(),
        }
        local repairedRecord = {
            runtime = {
                pathing = {
                    phase = "active",
                    navigationProvider = "engine_path",
                    ownerMode = "engine_path_waiting",
                    traversalAction = { kind = "window_climb" },
                },
                localNavigation = repairedNavigation,
            },
        }
        local requestsBeforeTimeoutRepair = requestCount
        PNC.EnginePathPlanner.RequestBudget.windowStartedAt = now
        PNC.EnginePathPlanner.RequestBudget.used =
            PNC.Const.ENGINE_PATH_REQUEST_BUDGET_PER_WINDOW
        local repairHandled, repairState = passageInternal.updateScriptedSpecialMove(
            body,
            repairedRecord,
            repairedRecord.runtime.pathing,
            now
        )
        T.truthy(repairHandled,
            "timed-out traversal did not hand off to route repair")
        T.equal(repairState, "traversal_repaired",
            "timed-out traversal did not report the route repair state")
        T.falsy(repairedNavigation.nativeActive,
            "route invalidation retained native movement ownership")
        T.falsy(repairedNavigation.requestPending,
            "route invalidation retained a pending native request")
        T.equal(repairedNavigation.plannedAt, 0,
            "route invalidation retained the previous request cooldown")
        T.equal(body.path2, nil, "route invalidation retained the previous path")
        T.equal(repairedRecord.runtime.pathing.traversalAction, nil,
            "route repair retained the scripted traversal")
        T.equal(routeRepairWarning.event, "route_failed",
            "timeout route repair did not emit its route diagnostic")
        T.equal(routeRepairWarning.reason, "traversal_hard_timeout",
            "timeout route repair diagnostic reason changed")

        PNC.EnginePathPlanner.GetSteeringTarget(repairedRecord, body, target)
        T.equal(requestCount, requestsBeforeTimeoutRepair,
            "exhausted request budget did not defer the repaired route")
        T.equal(repairedNavigation.nativeActive, false,
            "budget-deferred repair reclaimed native ownership early")
        T.equal(repairedNavigation.lastPlanReason, "native_budget_deferred",
            "deferred route repair lost its bounded retry reason")

        now = now + PNC.Const.ENGINE_PATH_REQUEST_BUDGET_WINDOW_MS
        PNC.EnginePathPlanner.GetSteeringTarget(repairedRecord, body, target)
        T.equal(requestCount, requestsBeforeTimeoutRepair + 1,
            "repaired route was not requested after the budget window")
        T.truthy(repairedNavigation.nativeActive,
            "replanned route did not restore native movement ownership")
        T.truthy(repairedNavigation.requestPending,
            "replanned route was not marked pending")
        T.equal(repairedNavigation.requestRevision, 9,
            "replanned route did not advance the request revision")
        T.equal(repairedNavigation.requestX, target.x,
            "replanned route lost the final target")
        T.equal(behavior.target.x, target.x,
            "replanned route did not call the Behavior2 adapter")

        local serverSource = T.read(SERVER_FILE)
            .. T.read(
                T.path("ProjectHoomans", "server", "PNC/")
                    .. "Server/Server/PNC_Server_SubsystemPumps.lua"
            )
        local serverRecordSource = T.read(
            "ProjectHoomans",
            "server",
            "PNC/Server/Server/PNC_Server_RecordProcessing.lua"
        )
        T.falsy(string.find(
                serverSource,
                'safeOptional("server_prepare.engine_path"',
                1,
                true
            ),
            "server tick must not duplicate the per-record native planner pump")
        T.contains(
            serverRecordSource,
            'PathService.Pump(record, zombie, "server_path_service")',
            "server records must own native progress and watchdog accounting"
        )
    end)

    T.test("living_corridor_and_economy", function()
        local root = debug.getinfo(1, "S").source:match("^@?(.*)/tests/") or "."
        local coreRoot = root .. "/../psychopatzCore"
        package.path = root .. "/Contents/mods/ProjectHoomans/" .. T.runtime("ProjectHoomans") .. "/media/lua/shared/?.lua;"
            .. root .. "/Contents/mods/ProjectHoomans/" .. T.runtime("ProjectHoomans") .. "/media/lua/server/?.lua;"
            .. coreRoot .. "/Contents/mods/PsychopatzCore/" .. T.runtime("PsychopatzCore") .. "/media/lua/shared/?.lua;" .. "/Contents/mods/PsychopatzCore/common/media/lua/shared/?.lua;"
            .. coreRoot .. "/Contents/mods/PsychopatzCore/" .. T.runtime("ProjectHoomans") .. "/media/lua/shared/?.lua;"
            .. package.path

        local SurvivorWorld = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorld"
        local CorridorGraph = SurvivorWorld.CorridorGraph
        local ScavengeLedger = SurvivorWorld.ScavengeLedger
        local WorldEvents = SurvivorWorld.Events

        PNC = PNC or {}
        PNC.Core = PNC.Core or { Now = function() return 1000 end }
        PNC.DirectorConfig = PNC.DirectorConfig or {}
        require "PNC/Core/Director/PNC_DirectorConfig/PNC_DirectorConfig_Population"
        require "PNC/Core/Base/PNC_Sandbox"
        PNC.PopulationSectors = PNC.PopulationSectors or {
            CountGroups = function() return 0 end,
            CountSettlements = function() return 0 end,
            Ensure = function() return nil, {} end,
            NeighborIDs = function() return {} end,
            Runtime = {},
        }
        local Budget = require "PNC/Director/Population/PNC_PopulationBudget"
        local Sustainability = require "PNC/Director/Population/PNC_CommunitySustainabilityService"

        -- 1. Auto-normalized Sandbox NPC Share Weights & Largest-Remainder Slicer.
        _G.SandboxVars = {
            ProjectHoomans = {
                WorldNPCShareLooters = 0.50,
                WorldNPCShareScavengers = 0.20,
                WorldNPCShareRefugees = 0.20,
                WorldNPCShareTraders = 0.10,
            },
        }
        local weights = PNC.Sandbox.WorldNPCShareWeights()
        assert(math.abs((weights.LOOTER + weights.SCAVENGER + weights.REFUGEE + weights.TRADER) - 1.0) < 0.001,
            "share weights must normalize to 1.0")
        local quotas = Budget.ComputeTypeQuotas(20)
        assert(quotas.LOOTER == 10 and quotas.SCAVENGER == 4 and quotas.REFUGEE == 4 and quotas.TRADER == 2,
            "expected 10/4/4/2 quotas for cap=20")

        -- 2. Player-owned NPCs (including former colonists who turn into refugees) are strictly excluded.
        local records = {
            { id = "wild_ref_1", alive = true, archetype = "REFUGEE" },
            { id = "wild_ref_2", alive = true, archetype = "REFUGEE" },
            { id = "wild_ref_3", alive = true, archetype = "REFUGEE" },
            { id = "wild_ref_4", alive = true, archetype = "REFUGEE" },
            -- Player-origin refugee (former colonist): MUST NOT count toward wild quota!
            { id = "ex_colonist_ref", alive = true, archetype = "REFUGEE", playerOrigin = true },
            -- Recruited colonist: MUST NOT count toward wild quota!
            { id = "colonist_1", alive = true, archetype = "LOOTER", recruited = true },
        }
        local counts = Budget.CountWildNPCsByType(records)
        assert(counts.REFUGEE == 4, "player-origin refugee must be excluded from wild count, got " .. tostring(counts.REFUGEE))
        assert(counts.LOOTER == 0, "recruited colonist must be excluded from wild count, got " .. tostring(counts.LOOTER))
        local canRef, curRef, qRef = Budget.CanSpawnArchetype("REFUGEE", 20, records)
        assert(canRef == false and curRef == 4 and qRef == 4, "wild refugee quota should be full at 4/4")
        local canLoot = Budget.CanSpawnArchetype("LOOTER", 20, records)
        assert(canLoot == true, "wild looter quota should still allow spawning")

        -- 3. Settlement supply sustainability: scavenger deposit + starvation collapse.
        CorridorGraph.Reset()
        WorldEvents.Reset()
        local commA = {
            id = "comm_alpha",
            name = "Muldraugh Outpost",
            home = { x = 10600, y = 9800, z = 0 },
            population = 5,
            resources = { food = 10, water = 10, supplies = 5 },
        }
        CorridorGraph.RegisterSettlementNode(commA.id, commA.home.x, commA.home.y, 0, { owner = "ai" })
        PNC.Communities = {
            Get = function(id) return id == commA.id and commA or nil end,
            List = function() return { commA } end,
        }

        -- Scavenger returns home and deposits 20 carriedSupplies via Core RosterPool into 6 canonical buckets.
        local scavGroup = { id = "g_scav_1", homeCommunityId = commA.id, carriedSupplies = 20 }
        local depOk, depInfo = Sustainability.DepositScavengerSupplies(scavGroup, 10)
        assert(depOk and depInfo.food > 10 and depInfo.water > 10 and depInfo.deposited >= 19
            and commA.resources.supplies == nil and scavGroup.carriedSupplies == 0,
            "scavenger deposit failed")

        -- Drain food to 0 and advance 48+ starvation hours -> emergent collapse!
        commA.resources.food = 0
        Sustainability.TickCommunity(commA, 100) -- initialize tick timestamp
        Sustainability.TickCommunity(commA, 124) -- +24h starving
        assert(commA.status ~= "COLLAPSED", "should not collapse after only 24h")
        local okCol, colState = Sustainability.TickCommunity(commA, 150) -- +26h = 50h starving -> collapse!
        assert(okCol and colState == "collapsed" and commA.status == "COLLAPSED", "expected settlement collapse at 50h")
        assert(not CorridorGraph.HasSettlementWithin(commA.home.x, commA.home.y, 50),
            "collapsed settlement must unregister from CorridorGraph")
        local evs = WorldEvents.List()
        local hasShortage, hasCollapsed = false, false
        for i = 1, #evs do
            if evs[i].kind == "SUPPLY_SHORTAGE" then hasShortage = true end
            if evs[i].kind == "SETTLEMENT_COLLAPSED" then hasCollapsed = true end
        end
        assert(hasShortage, "expected SUPPLY_SHORTAGE Core world event before collapse")
        assert(hasCollapsed, "expected SETTLEMENT_COLLAPSED Core world event")

        -- 4. Player base Tier-1 hub registration enforces 400-tile hard / 800-tile preferred spacing.
        CorridorGraph.RegisterSettlementNode("player_main_base", 5000, 5000, 0, { owner = "player" })
        assert(CorridorGraph.HasSettlementWithin(5300, 5000, 400), "300 tiles from player base must be blocked by 400-tile hard spacing")
        assert(not CorridorGraph.HasSettlementWithin(5500, 5000, 400), "500 tiles from player base must be allowed")
        assert(PNC.DirectorConfig.Population.SETTLEMENT_HARD_MIN_DISTANCE == 400, "SETTLEMENT_HARD_MIN_DISTANCE must be 400")
        assert(PNC.DirectorConfig.Population.SETTLEMENT_PREFERRED_DISTANCE == 800, "SETTLEMENT_PREFERRED_DISTANCE must be 800")

        print("PASS pnc_living_corridor_and_economy_smoke")
    end)

    T.test("mobile_ambient", function()
        -- uses shared kernel T
        local SHARED = T.path("ProjectHoomans", "shared", "PNC/Core/")
        local SERVER = T.path("ProjectHoomans", "server", "PNC/")

        local function site(id, minX, minY, maxX, maxY)
            return PNC.CommunityTypes.NormalizeSite({
                id = id,
                kind = "building",
                home = {
                    x = (minX + maxX) / 2,
                    y = (minY + maxY) / 2,
                    z = 0,
                    radius = 8,
                },
                bounds = {
                    minX = minX, minY = minY,
                    maxX = maxX, maxY = maxY,
                    minZ = 0, maxZ = 0,
                },
            }, id)
        end

        function isClient() return false end
        function isServer() return true end
        function getGameTime()
            return { getWorldAgeHours = function() return 8 end }
        end

        Events = {
            OnInitGlobalModData = { Add = function() end },
            OnSave = { Add = function() end },
        }

        PNC = {}
        local diagnosticCounters = {}
        local diagnosticGauges = {}
        local diagnosticTimings = {}
        PNC.PerformanceScalingDiagnostics = {
            BeginTiming = function(name)
                return name, 0
            end,
            EndTiming = function(name)
                diagnosticTimings[name] = (diagnosticTimings[name] or 0) + 1
            end,
            Increment = function(name, amount)
                diagnosticCounters[name] = (diagnosticCounters[name] or 0)
                    + (tonumber(amount) or 1)
            end,
            SetGauge = function(name, value)
                diagnosticGauges[name] = value
            end,
        }
        T.load(SHARED .. "Base/PNC_Core.lua")
        T.load(SHARED .. "Base/PNC_Constants.lua")
        T.load(SHARED .. "Relationships/PNC_EntityRef.lua")
        T.load(SHARED .. "Factions/PNC_FactionConstants.lua")
        T.load(SHARED .. "Factions/PNC_FactionArchetypes.lua")
        T.load(SHARED .. "Communities/PNC_CommunityConstants.lua")
        T.load(SHARED .. "Communities/PNC_CommunityProfiles.lua")
        T.load(SHARED .. "Communities/PNC_CommunityMath.lua")
        T.load(SHARED .. "Communities/PNC_CommunityTypes.lua")
        T.load(SHARED .. "Factions/PNC_FactionTypes.lua")

        PNC.Registry = { Data = {} }
        function PNC.Registry.Get(id) return PNC.Registry.Data[tostring(id)] end
        function PNC.Registry.MarkDirty(_recordOrID, _domain) return true end
        PNC.OrderSystem = {
            SetOrder = function(record, order)
                record.orderSpec = PNC.Core.DeepCopy(order)
            end,
        }
        PNC.Factions = {
            Registry = { byID = {} },
            IsMobileGroup = function(faction)
                return faction and faction.mobile and faction.mobile.active == true
            end,
            Get = function(id)
                return PNC.Factions.Registry.byID[id]
            end,
        }

        T.load(SERVER .. "Communities/PNC_CommunitySiteResolver.lua")
        T.load(SERVER .. "Director/PNC_MobileGroupDirector.lua")

        local Zones = require "PsychopatzCore/World/PC_ZoneRegistry"
        Zones.import({ byID = {} })
        Zones.register({
            id = "base_zone_player",
            ownerType = "projecthoomans.base",
            ownerId = "base_player",
            type = "base",
            geometry = {
                levels = {
                    [0] = { rows = {
                        [100] = { 90, 110 },
                        [101] = { 90, 110 },
                    } },
                },
            },
        })

        local owned = site("community_site_owned", 95, 99, 105, 103)
        local safe = site("community_site_safe", 300, 300, 310, 310)
        local ambientFaction = {
            id = "faction_ambient",
            archetypeID = "trader",
            memberIDs = { npc_ambient = true },
            mobile = {
                active = true,
                controlMode = PNC.FactionConstants.MOBILE_CONTROL_AMBIENT,
                pathMode = PNC.FactionConstants.MOBILE_PATH_RANDOM,
                site = safe,
                ambient = {
                    phase = PNC.FactionConstants.MOBILE_AMBIENT_DAY,
                    objective = PNC.FactionConstants.MOBILE_AMBIENT_ROAD,
                    target = {
                        kind = "nav",
                        x = 400, y = 400, z = 0, radius = 20,
                        bounds = { minX = 390, minY = 390, maxX = 410, maxY = 410 },
                    },
                },
            },
        }
        PNC.Factions.Registry.byID[ambientFaction.id] = ambientFaction
        PNC.Registry.Data.npc_ambient = {
            id = "npc_ambient",
            alive = true,
            tacticalClass = "neutral",
            x = 300, y = 300, z = 0,
            anchorX = 300, anchorY = 300, anchorZ = 0,
            orderSpec = { kind = PNC.Const.ORDER_GUARD },
            runtime = {},
        }

        local H = PNC.MobileGroupDirectorInternal
        PNC.CommunitySiteResolver.FindSpawnPoints = function(value)
            return { { x = value.home.x, y = value.home.y, z = value.home.z } }
        end
        PNC.CommunitySiteResolver.FindRandomHouse = function(options)
            T.truthy(type(options.siteFilter) == "function",
                "shelter selection installs a site filter")
            if options.siteFilter(owned) then return owned, "wrong_filter" end
            return safe, "safe_house"
        end
        PNC.CommunitySiteResolver.FindAvailableNear = function(_, _, _, options)
            return options.siteFilter(safe) and safe or nil, "nearby_safe_house"
        end

        T.equal(H.AmbientPhase(8), PNC.FactionConstants.MOBILE_AMBIENT_DAY,
            "morning selects the day phase")
        T.equal(H.AmbientPhase(22), PNC.FactionConstants.MOBILE_AMBIENT_NIGHT,
            "night selects the shelter phase")
        T.equal(H.IsValidShelterSite(owned), false,
            "building overlapping player territory is rejected")
        T.equal(H.IsValidShelterSite({
            kind = "radius", home = safe.home, bounds = safe.bounds,
        }), false, "radius sites cannot become shelters")
        local shelterTarget = T.truthy(H.FindShelterTarget(ambientFaction, 22),
            "ambient shelter target is selected")
        T.equal(shelterTarget.siteID, safe.id,
            "shelter selection skips player-owned building")

        local strategic = {
            id = "faction_looters",
            archetypeID = "looter",
            mobile = {
                active = true,
                controlMode = PNC.FactionConstants.MOBILE_CONTROL_STRATEGIC,
                pathMode = PNC.FactionConstants.MOBILE_PATH_PLAYER,
                site = safe,
            },
        }
        PNC.Factions.Registry.byID[strategic.id] = strategic
        PNC.BaseService = {
            GetForFaction = function(id)
                return id == "faction_player" and {
                    id = "base_player",
                    factionId = "faction_player",
                    baseZoneId = "base_zone_player",
                } or nil
            end,
            BuildSnapshot = function()
                return { geometry = { bounds = {
                    minX = 90, minY = 90, maxX = 110, maxY = 110, minZ = 0,
                } } }
            end,
        }
        PNC.Core.ForEachPlayer = function(callback)
            callback({})
        end
        PNC.Factions.GetPlayerFaction = function()
            return { id = "faction_player" }
        end
        local baseTarget = T.truthy(H.FindPlayerBaseTarget(strategic),
            "player base target is discovered")
        T.equal(baseTarget.baseID, "base_player",
            "strategic target points at the registered player base")
        strategic.mobile.strategicTarget = baseTarget
        local strategicOrder = H.MobileOrder(
            strategic,
            strategic.mobile,
            strategic.mobile.site
        )
        T.equal(strategicOrder.kind, PNC.Const.ORDER_HOSTILE_HUNT,
            "strategic looters retain hostile hunt")
        T.equal(strategicOrder.x, baseTarget.x,
            "hostile hunt anchor uses player base coordinates")

        PNC.Factions.UpdateMobileGroup = function(id, patch)
            local faction = PNC.Factions.Registry.byID[id]
            for key, value in pairs(patch or {}) do
                faction.mobile[key] = PNC.Core.DeepCopy(value)
            end
            return true, "updated", faction.mobile
        end
        local controlOk = PNC.MobileGroupDirector.SetControlMode(
            strategic.id,
            PNC.FactionConstants.MOBILE_CONTROL_STRATEGIC
        )
        T.truthy(controlOk, "debug control mode keeps strategic ownership")
        T.equal(strategic.mobile.pathMode,
            PNC.FactionConstants.MOBILE_PATH_PLAYER,
            "strategic control forces player path mode")
        local shelterFaction, shelterRefresh = H.RefreshAmbient(
            ambientFaction,
            22
        )
        T.truthy(shelterFaction and shelterRefresh,
            "ambient controller changes objective at night")
        T.equal(ambientFaction.mobile.ambient.objective,
            PNC.FactionConstants.MOBILE_AMBIENT_SHELTER,
            "night objective is shelter")
        T.equal(PNC.Registry.Data.npc_ambient.orderSpec.roamMode,
            PNC.Const.ROAM_MODE_SHELTER,
            "night objective repairs members toward shelter")
        H.FindRoadTarget = function()
            return {
                kind = "nav",
                x = 450, y = 450, z = 0, radius = 20,
                bounds = { minX = 440, minY = 440, maxX = 460, maxY = 460 },
            }, "test_nav"
        end
        local roadFaction, roadRefresh = H.RefreshAmbient(ambientFaction, 8)
        T.truthy(roadFaction and roadRefresh,
            "ambient controller changes objective in the morning")
        T.equal(ambientFaction.mobile.ambient.objective,
            PNC.FactionConstants.MOBILE_AMBIENT_ROAD,
            "morning objective is road")

        PNC.Registry.Data.npc_ambient.orderSpec = { kind = PNC.Const.ORDER_GUARD }
        local repaired = H.RepairMobileOrders(ambientFaction)
        T.equal(repaired, 1, "ambient objective repairs a replaced member order")
        T.equal(PNC.Registry.Data.npc_ambient.orderSpec.roamMode,
            PNC.Const.ROAM_MODE_ROAD,
            "repaired ambient order returns to Nav roaming")

        local objectiveGroup = {
            id = "agroup_mobile_live",
            location = { id = "origin" },
            state = "ACTIVE",
            simulation = { lod = "ACTIVE" },
        }
        local abstractBeginCalls = 0
        PNC.AbstractGroups = {
            FindByFactionID = function() return objectiveGroup end,
            HasLiveMembers = function() return true end,
            RefreshLOD = function() return "ACTIVE" end,
        }
        PNC.AbstractLocations = {
            Register = function(location) return location end,
        }
        PNC.AbstractTraversal = {
            Begin = function()
                abstractBeginCalls = abstractBeginCalls + 1
                return true
            end,
        }
        PNC.AbstractGroupManagerInternal = { Touch = function() end }
        local synced = H.SyncAbstractObjective(
            ambientFaction,
            PNC.FactionConstants.MOBILE_AMBIENT_ROAD,
            {
                kind = "nav",
                x = 450, y = 450, z = 0,
                radius = 20,
                bounds = { minX = 440, minY = 440, maxX = 460, maxY = 460 },
            },
            8
        )
        T.truthy(synced, "live ambient objective synchronizes")
        T.equal(abstractBeginCalls, 0,
            "live ambient objective does not start abstract traversal")

        PNC.AbstractGroups.HasLiveMembers = function() return false end
        objectiveGroup.state = "ACTIVE"
        local abstractSynced = H.SyncAbstractObjective(
            ambientFaction,
            PNC.FactionConstants.MOBILE_AMBIENT_ROAD,
            {
                kind = "nav",
                x = 500, y = 500, z = 0,
                radius = 20,
                bounds = { minX = 490, minY = 490, maxX = 510, maxY = 510 },
            },
            8
        )
        T.truthy(abstractSynced, "abstract ambient objective synchronizes")
        T.equal(abstractBeginCalls, 1,
            "abstract ambient objective still starts traversal")

        -- A scheduled ambient pump should amortize expensive target discovery instead
        -- of refreshing every due faction in one callback.
        PNC.AbstractGroups = nil
        PNC.AbstractTraversal = nil
        local pumpFactions = {}
        for index = 1, 3 do
            local faction = {
                id = "faction_pump_" .. tostring(index),
                status = "active",
                archetypeID = "trader",
                memberIDs = {},
                mobile = {
                    active = true,
                    controlMode = PNC.FactionConstants.MOBILE_CONTROL_AMBIENT,
                    pathMode = PNC.FactionConstants.MOBILE_PATH_RANDOM,
                    site = safe,
                    ambient = {
                        phase = PNC.FactionConstants.MOBILE_AMBIENT_DAY,
                        objective = PNC.FactionConstants.MOBILE_AMBIENT_ROAD,
                    },
                },
            }
            pumpFactions[faction.id] = faction
        end
        PNC.Factions.Registry.byID = pumpFactions
        local originalShelterTarget = H.FindShelterTarget
        local shelterSelections = 0
        H.FindShelterTarget = function()
            shelterSelections = shelterSelections + 1
            return {
                kind = "building",
                siteID = safe.id,
                x = safe.home.x, y = safe.home.y, z = safe.home.z,
                radius = safe.home.radius,
                bounds = safe.bounds,
            }, "test_shelter"
        end
        PNC.MobileGroupDirector.AmbientCursor = 1
        local pumpProcessed = PNC.MobileGroupDirector.PumpAmbient(22, 12)
        T.equal(pumpProcessed, 1,
            "ambient pump stops after one expensive target selection")
        T.equal(shelterSelections, 1,
            "ambient pump performs one target selection per callback")
        local nextPumpProcessed = PNC.MobileGroupDirector.PumpAmbient(22, 12)
        T.equal(nextPumpProcessed, 1,
            "ambient pump resumes on the next due faction")
        T.equal(shelterSelections, 2,
            "ambient target selection remains amortized across callbacks")
        T.truthy(diagnosticCounters["MobileAmbient.PumpCalls"] >= 2,
            "ambient pump diagnostics count scheduled callbacks")
        T.truthy(diagnosticTimings["MobileAmbient.PumpAmbient"] >= 2,
            "ambient pump diagnostics sample the full callback")
        T.truthy(diagnosticTimings["MobileAmbient.ExpirePlayerRoamArea"] >= 2,
            "ambient pump diagnostics sample player-roam checks")
        T.equal(diagnosticGauges["MobileAmbient.LastTargetSelections"], 1,
            "ambient pump diagnostics report the bounded selection count")
        H.FindShelterTarget = originalShelterTarget
    end)

    T.test("mobile_canonical_member_preset", function()
        -- uses shared kernel T
        local generation = T.read(
            "ProjectHoomans", "server",
            "PNC/Director/MobileGroupDirector/PNC_MobileGroupDirector_Generation.lua")
        local definition = T.read(
            "ProjectHoomans", "shared",
            "PNC/Core/Base/PNC_Types/PNC_Types_Definition.lua")
        local lifecycle = T.read(
            "ProjectHoomans", "shared",
            "PNC/Core/API/PNC_API/Lifecycle.lua")
        local templates = T.read(
            "ProjectHoomans", "shared",
            "PNC/Core/Inventory/PNC_Inventory/PNC_Inventory_Templates.lua")

        T.contains(generation, "memberSpecs",
            "mobile generation accepts one canonical spec per member")
        T.contains(generation, "personalInventory",
            "mobile generation transports the Core inventory payload")
        T.contains(definition, "inventoryAuthority",
            "PNC definitions preserve canonical inventory authority")
        T.contains(definition, "personalInventory",
            "PNC definitions preserve canonical Core inventory")
        T.contains(lifecycle, "inventoryAuthority",
            "PNC spawn finalization honors canonical inventory")
        T.contains(templates, "canonical",
            "PNC inventory templates have a canonical exact-item path")
    end)

    T.test("mobile_debug_model", function()
        -- uses shared kernel T
        PNC = {}
        T.load(
            "ProjectHoomans",
            "client",
            "PNC/UI/Mobile/PNC_MobileGroupDebugModel.lua"
        )

        local Model = PNC.MobileGroupDebugModel

        local road = {
            active = true,
            ambient = {
                objective = "road",
                target = { kind = "nav", x = 10, y = 20, z = 0 },
            },
        }
        T.equal(Model.State(road), "road_roaming",
            "road lobby has a distinct lifecycle state")
        T.equal(Model.StateText(road), "ROAD ROAMING",
            "road lifecycle label")
        T.contains(Model.TargetText(road), "nav / anonymous @ 10, 20, 0",
            "road objective target")

        local street = { active = true, ambient = { objective = "shelter" } }
        T.equal(Model.State(street), "street_roaming",
            "non-road ambient group stays street roaming")

        local travel = {
            active = true,
            activity = "traveling_to_settlement",
            groupState = "TRAVELING",
            presence = "abstract",
            travel = {
                kind = "settlement",
                startedAt = 10,
                destination = {
                    kind = "player_colony",
                    baseID = "base_1",
                    locationID = "aloc_base_1",
                    x = 110,
                    y = 120,
                    z = 0,
                },
            },
        }
        T.equal(Model.State(travel), "en_route",
            "traveling group uses the abstract traversal state")
        T.equal(Model.Presence(travel), "abstract",
            "mobile presence is visible")
        T.contains(Model.TargetText(travel), "base_1",
            "settlement target is visible")
        T.near(Model.Progress(travel, { stateEndsAt = 30 }, 20),
            0.5, 0.0001, "travel progress")

        travel.groupState = "ARRIVED"
        T.equal(Model.State(travel), "arrival_pending",
            "mobile activity exposes a stale arrival handoff")

        local override = {
            active = true,
            debugState = "arrival_pending",
        }
        T.equal(Model.State(override), "arrival_pending",
            "server lifecycle override is respected")
    end)
end)

return T.finish("abstract_world_travel.abstract_world_travel_alpha")
