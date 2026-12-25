-- Consolidated ProjectHoomans domain test suite: combat_zombies/combat_zombies_delta (14 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("combat_zombies.combat_zombies_delta", function()
    T.test("threat_guard", function()
        -- uses shared kernel T
        local now = 1000
        local threatActive = true
        local interruptions = 0
        local engagements = 0
        local clears = 0
        local threatScans = 0
        local target = {
            kind = "zombie",
            zombieId = 101,
            x = 11,
            y = 10,
            z = 0,
            visible = true,
            threatening = true,
            lastSeenAt = -3000,
        }

        PNC = {
            Const = {
                ORDER_CAMP = "camp",
                ORDER_GUARD = "guard",
                ORDER_PATROL = "patrol",
                ORDER_ROAM = "roam",
                ORDER_LUMBER = "lumber",
                ORDER_FISHING = "fishing",
                ORDER_SCAVENGE = "scavenge",
                ATTACK_TYPE_AUTO = "auto",
                ATTACK_TYPE_NONE = "none",
                CAMP_ENGAGE_RADIUS = 3,
                CAMP_RADIUS = 3,
                GUARD_ENGAGE_RADIUS = 4,
                GUARD_RADIUS = 4,
                TARGET_IMMEDIATE_THREAT_RADIUS = 6,
                THREAT_GUARD_SCAN_MS = 350,
                THREAT_GUARD_VALIDATE_MS = 250,
                THREAT_GUARD_RELEASE_GRACE_MS = 900,
            },
            Core = {
                Now = function() return now end,
                ResolvePlayerByOnlineID = function(id)
                    if id ~= 7 then return nil end
                    return {
                        getX = function() return 30 end,
                        getY = function() return 30 end,
                        getZ = function() return 0 end,
                    }
                end,
            },
            Perception = {
                IsActualZombieTarget = function(value)
                    return value and value.kind == "zombie"
                end,
            },
            BehaviorTargeting = {
                UpdateTargetFromWorld = function(_, current)
                    return threatActive and current or nil
                end,
                ResolveImmediateZombieThreat = function()
                    threatScans = threatScans + 1
                    return threatActive and target or nil
                end,
            },
            BehaviorCompanion = {
                Internal = {
                    ResolveThreatTarget = function(_, constraint, options)
                        if options.areaDefense == true then
                            T.equal(options.areaDefense, true,
                                "passive threat guard uses area-defense targeting")
                        else
                            T.equal(options.areaDefense, false,
                                "follow threat guard uses owner-defense targeting")
                            T.equal(options.ownerEngaged, false,
                                "follow-idle defense does not broaden to hunting")
                        end
                        T.truthy(constraint.radius,
                            "passive threat guard supplies an engagement radius")
                        return threatActive and target or nil
                    end,
                    EngageResolvedTarget = function(record, _, resolved)
                        engagements = engagements + 1
                        record.runtime.target = resolved
                        return true
                    end,
                },
            },
            BehaviorCommon = {
                SetCombatDebug = function() end,
                SetCombatTarget = function(record, resolved)
                    record.runtime.target = resolved
                    return true
                end,
                ClearCombatTarget = function(record)
                    clears = clears + 1
                    record.runtime.target = nil
                    record.runtime.inCombatUntil = 0
                end,
            },
            AnimationScenes = {
                Interrupt = function(record, _, reason)
                    T.equal(reason, "combat",
                        "threat guard interrupts a passive presentation for combat")
                    interruptions = interruptions + 1
                    record.runtime.animationScene = nil
                    return true
                end,
            },
        }

        local ThreatGuard = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Behaviors/ThreatGuard/PNC_BehaviorThreatGuard.lua"
        )

        local facilityRecord = {
            id = "facility-worker",
            alive = true,
            attackType = "auto",
            x = 10,
            y = 10,
            z = 0,
            runtime = {
                facilityActivity = {
                    capability = "living",
                    seating = true,
                    taskLeaseId = "lease-1",
                    startedAt = 1,
                    previousOrder = {
                        kind = "camp",
                        x = 10,
                        y = 10,
                        z = 0,
                        radius = 3,
                    },
                },
                animationScene = {
                    id = "facility.living.sitFurniture",
                    blocking = true,
                },
            },
            orderSpec = { kind = "facility_activity", capability = "living" },
        }

        T.truthy(ThreatGuard.Tick(facilityRecord, {}, now),
            "facility activity enters the temporary threat guard")
        T.equal(facilityRecord.activeBehavior, "CombatGuard:engaged",
            "all passive owners expose the same combat guard behavior")
        T.equal(engagements, 1, "facility threat enters the shared combat pipeline")
        T.equal(interruptions, 1, "facility presentation is interrupted once")
        T.equal(facilityRecord.orderSpec.kind, "facility_activity",
            "temporary combat preserves the durable facility order")
        T.truthy(facilityRecord.runtime.facilityActivity,
            "temporary combat preserves the facility task lease state")

        threatActive = false
        now = 1250
        T.truthy(ThreatGuard.Tick(facilityRecord, {}, now),
            "threat guard holds briefly while reacquiring a lost target")
        T.equal(facilityRecord.activeBehavior, "CombatGuard:reacquiring",
            "target loss uses a bounded reacquisition phase")

        now = 2000
        T.falsy(ThreatGuard.Tick(facilityRecord, {}, now),
            "facility owner resumes after the threat-loss grace period")
        T.equal(clears, 1, "threat guard clears its transient combat target once")
        T.falsy(facilityRecord.runtime.threatGuard,
            "threat guard state is removed after combat ends")
        local scansAfterRelease = threatScans
        now = 2100
        T.falsy(ThreatGuard.Tick(facilityRecord, {}, now),
            "passive threat scans remain quiet during the scan interval")
        T.equal(threatScans, scansAfterRelease,
            "inactive threat probing retains its scan throttle")

        target.x = 31
        target.y = 30
        target.threatening = false
        threatActive = true
        now = 3000
        local workRecord = {
            id = "zone-worker",
            alive = true,
            attackType = "auto",
            x = 30,
            y = 30,
            z = 0,
            runtime = {},
            orderSpec = {
                kind = "production_work",
                x = 30,
                y = 30,
                z = 0,
                operation = "CRAFT",
            },
        }

        T.truthy(ThreatGuard.Tick(workRecord, {}, now),
            "zone work enters the same temporary threat guard for a nearby zombie")
        T.equal(workRecord.activeBehavior, "CombatGuard:engaged",
            "zone work uses the shared combat guard behavior")
        T.equal(engagements, 2, "zone work enters the shared combat pipeline")

        -- A record can be rendered as "Idle" before its durable guard fallback has
        -- been normalized. ThreatGuard must still defend the live NPC without
        -- inventing or mutating an order.
        target.x = 31
        target.y = 30
        target.threatening = true
        local idleRecord = {
            id = "unassigned-idle",
            alive = true,
            attackType = "auto",
            tacticalClass = "colonist",
            x = 30,
            y = 30,
            z = 0,
            runtime = {},
            orderSpec = {},
            activeBehavior = "Idle",
        }

        local idleContext = ThreatGuard.Internal.ResolveContext(idleRecord)
        T.truthy(idleContext, "idle context is admitted")
        T.equal(idleContext.source, "idle", "idle context has an explicit source")
        T.equal(idleContext.radius, 4, "idle context uses the guard engagement radius")
        T.truthy(ThreatGuard.Internal.IsThreat(target, idleContext),
            "idle context accepts the nearby zombie")
        T.truthy(ThreatGuard.Tick(idleRecord, {}, now),
            "an unassigned idle NPC enters the shared threat guard")
        T.equal(idleRecord.activeBehavior, "CombatGuard:engaged",
            "idle defense takes tactical ownership before passive fallback behavior")
        T.equal(engagements, 3,
            "idle defense enters the shared combat pipeline")
        T.equal(idleRecord.orderSpec.kind, nil,
            "idle defense does not invent or mutate a durable order")

        local followIdleRecord = {
            id = "follow-idle",
            alive = true,
            attackType = "auto",
            tacticalClass = "colonist",
            ownerOnlineID = 7,
            x = 29,
            y = 30,
            z = 0,
            runtime = {
                followState = { ownerEngaged = false },
            },
            orderSpec = { kind = "follow", ownerOnlineID = 7 },
        }

        local followContext = ThreatGuard.Internal.ResolveContext(followIdleRecord)
        T.truthy(followContext, "follow-idle context is admitted")
        T.equal(followContext.targetPolicy, "owner",
            "follow-idle context selects owner protection")
        T.equal(followContext.x, 30,
            "follow-idle defense is anchored to the protected owner")
        T.truthy(ThreatGuard.Tick(followIdleRecord, {}, now),
            "follow-idle NPC enters the shared threat guard")
        T.equal(followIdleRecord.activeBehavior, "CombatGuard:engaged",
            "follow-idle defense takes tactical ownership")
        T.equal(engagements, 4,
            "follow-idle defense enters the shared combat pipeline")

        local wakingRecord = {
            id = "waking-sleeper",
            alive = true,
            attackType = "auto",
            x = 30,
            y = 30,
            z = 0,
            runtime = {
                facilityActivity = {
                    capability = "sleep",
                    sleepWakePending = true,
                    previousOrder = { kind = "colony_home", x = 30, y = 30,
                        z = 0, radius = 3 },
                },
            },
            orderSpec = { kind = "facility_activity", capability = "sleep" },
        }

        T.falsy(ThreatGuard.Tick(wakingRecord, {}, now),
            "sleep wake cleanup retains ownership during its native release")
        T.falsy(wakingRecord.runtime.threatGuard,
            "sleep wake cleanup does not create a competing combat lease")
    end)

    T.test("unified_ai_combat_cone_and_debug", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "common_lua" },
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "server" },
            { "ProjectHoomans", "client" },
            { "PsychopatzCore", "common" },
        })

        local now = 10000
        Events = {
            OnGameBoot = { Add = function() end },
            OnInitGlobalModData = { Add = function() end },
            EveryTenMinutes = { Add = function() end },
            OnTick = { Add = function() end },
            OnWorldSound = { Add = function() end },
        }
        isServer = function() return true end
        isClient = function() return false end
        getText = function(key) return key end

        require "PsychopatzCore/Composition/PC_SharedComposition"
        PsychopatzCore.RuntimeRole = PsychopatzCore.RuntimeRole or {}
        PsychopatzCore.RuntimeRole.AllowsServerCode = function() return true end

        local okBus, ShockBus = PsychopatzCore.Require("core.shocking_events", "unified_ai_cone_smoke")
        T.truthy(okBus and ShockBus and type(ShockBus.Emit) == "function",
            "ShockingEventBus must resolve for debug smoke")
        ShockBus.Reset()

        local losCalls = {}
        local worldZombies = {}
        local records = {}
        local liveZombies = {}
        local players = {}

        local function distSq(x1, y1, x2, y2)
            local dx = (x2 or 0) - (x1 or 0)
            local dy = (y2 or 0) - (y1 or 0)
            return dx * dx + dy * dy
        end

        PNC = {
            Const = {
                PRESENCE_LIVE = "live",
                ZOMBIE_TARGET_RADIUS = 16,
                ROAM_TARGET_RADIUS = 16,
                COMBAT_HORDE_RADIUS = 5.5,
                PERCEPTION_FRAME_MS = 200,
                PERCEPTION_FRAME_MOVE_TOLERANCE = 0.5,
                PERCEPTION_LOS_MAX_CANDIDATES = 4,
                COMBAT_DEBUG_CONE_RADIUS = 14,
                COMBAT_DEBUG_CONE_ANGLE_DEGREES = 110,
                COMBAT_DEBUG_CONE_HALF_ANGLE_DEGREES = 55,
                DEBUG_OVERLAY_RADIUS = 16,
                BODY_TAG_VERSION = 1,
                BODY_SHELL_VERSION = 1,
                BODY_SHELL_OUTFIT = "PNC_Carrier",
                BODY_SHELL_CARRIER_VERSION = 1,
            },
            Core = {
                Now = function() return now end,
                IsAuthority = function() return true end,
                IsServerOnly = function() return false end,
                IsClientOnly = function() return false end,
                DistanceSq = distSq,
                IsManagedNPCBody = function() return false end,
                IsFriendlyPlayer = function() return false end,
                CanTargetNPC = function(att, target) return att and target and att.id ~= target.id end,
                GetAttackDirection = function() return 1, 0 end,
                LogInfo = function() end,
                LogWarn = function() end,
                DeepCopy = function(v)
                    if type(v) ~= "table" then return v end
                    local out = {}
                    for k, val in pairs(v) do
                        if type(val) == "table" then
                            local sub = {}
                            for sk, sv in pairs(val) do sub[sk] = sv end
                            out[k] = sub
                        else
                            out[k] = val
                        end
                    end
                    return out
                end,
            },
            Registry = {
                Data = records,
                Get = function(id) return records[tostring(id or "")] end,
                GetLiveZombie = function(id) return liveZombies[tostring(id or "")] end,
                IsLiveRecord = function(rec)
                    return type(rec) == "table" and rec.alive ~= false
                end,
                ForEachLive = function(fn)
                    for _, rec in pairs(records) do
                        if rec and rec.alive ~= false then fn(rec) end
                    end
                end,
            },
            Relationships = {
                AreNPCsEnemies = function(a, b)
                    return type(a) == "table" and type(b) == "table"
                        and a.id ~= b.id
                        and a.faction ~= b.faction
                end,
            },
            SpatialIndex = {
                QueryZombies = function() return worldZombies end,
                QueryPlayers = function() return players end,
                QueryNPCs = function()
                    local out = {}
                    for _, rec in pairs(records) do out[#out + 1] = rec end
                    return out
                end,
            },
            Perception = {
                Internal = {},
                GetZombieCandidatesAt = function() return worldZombies end,
                CanAttackTarget = function(_, target) return target ~= nil end,
                HasTargetLOS = function(_, target)
                    losCalls[#losCalls + 1] = target and target.id or "?"
                    return true
                end,
                HasLOSBetween = function() return true end,
                GetAllPlayers = function() return players end,
            },
            BehaviorCommon = { HaltMovement = function() end },
            Tasking = {
                Claims = { GetDiagnostics = function() return { activeCount = 1 } end },
                Queries = {
                    BuildBrain = function(id)
                        return {
                            activeTaskKind = "Guard",
                            activeBand = "Security",
                            activeSourceDomain = "Combat",
                            claims = { { kind = "position" } },
                            scenarioId = "scenario.guard_gate",
                            autonomyAdId = "ad.watch_perimeter",
                        }
                    end,
                },
                Commands = {
                    Reevaluate = function(id, reason)
                        return true, { kind = "Reeval:" .. tostring(reason) }
                    end,
                },
            },
            WorkService = {
                ReconcileHandlers = {
                    farming = function() end,
                    corpse_haul = function() end,
                },
            },
            Network = {
                Internal = { SnapshotParts = {} },
                ClientState = {},
            },
            NetworkSnapshots = {},
        }

        T.load("ProjectHoomans", "shared", "PNC/ReactionPolicy/Registry.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Perception/PNC_PerceptionService.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Perception/PNC_Perception_Frame.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Perception/PNC_Perception/Visibility.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Perception/PNC_Perception/ThreatHistory.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Perception/PNC_Perception/ActorSearch.lua")

        -- Override CanSeeWorldObject AFTER Visibility.lua loads so we observe mock LOS calls
        PNC.Perception.CanSeeWorldObject = function(_, obj)
            losCalls[#losCalls + 1] = obj and obj.id or "?"
            return true, "clear"
        end

        -- 1. Combat view-cone pre-filtering, 2.5m peripheral ring, recentThreat bypass, LOS budget
        local function mockZombie(id, x, y)
            local md = { PNC_ZombieID = id }
            return {
                id = id,
                isDead = function() return false end,
                getX = function() return x end,
                getY = function() return y end,
                getZ = function() return 0 end,
                getModData = function() return md end,
            }
        end

        local npc1 = {
            id = "npc_1",
            name = "Alice",
            x = 0,
            y = 0,
            z = 0,
            alive = true,
            presenceState = "live",
            perceptionProfileId = "profile.colonist_default",
            runtime = {
                facingDirX = 1,
                facingDirY = 0,
            },
        }
        records["npc_1"] = npc1

        -- Populate 6 behind zombies outside peripheral (>2.5m) plus 2 front zombies + 1 close behind + 1 recentThreat
        worldZombies = {}
        for i = 1, 6 do
            worldZombies[#worldZombies + 1] = mockZombie("behind_" .. i, -(3 + i), 0)
        end
        local peripheralZ = mockZombie("periph_back", -2.0, 0)
        local recentThreatZ = mockZombie("recent_back", -9.0, 0)
        local frontZ1 = mockZombie("front_1", 6.0, 0.5)
        local frontZ2 = mockZombie("front_2", 10.0, -0.5)
        worldZombies[#worldZombies + 1] = peripheralZ
        worldZombies[#worldZombies + 1] = recentThreatZ
        worldZombies[#worldZombies + 1] = frontZ1
        worldZombies[#worldZombies + 1] = frontZ2
        npc1.runtime.recentThreat = { kind = "zombie", id = "recent_back" }

        losCalls = {}
        local visible = PNC.Perception.GetVisibleZombieEntries(npc1, 16)
        T.equal(#visible, 4,
            "expected periph_back, recent_back, front_1, front_2 to pass vision cone despite 6 behind zombies ahead in array")
        T.equal(#losCalls, 4,
            "LOS budget must only be charged for cone-passing candidates (no LOS wasted on behind zombies)")
        T.truthy((npc1.runtime.perceptionFrame.coneRejectedCount or 0) >= 6,
            "coneRejectedCount must record behind zombies skipped before LOS")

        -- Enemy actor search cone check (facing east, behind hostile skipped, front hostile selected)
        npc1.isHostile = true
        npc1.faction = "raiders"
        local behindHostile = {
            id = "npc_behind_hostile",
            alive = true,
            x = -6, y = 0, z = 0,
            isHostile = true, faction = "guards",
        }
        local frontHostile = {
            id = "npc_front_hostile",
            alive = true,
            x = 8, y = 0, z = 0,
            isHostile = true, faction = "guards",
        }
        records["npc_behind_hostile"] = behindHostile
        records["npc_front_hostile"] = frontHostile
        liveZombies["npc_behind_hostile"] = mockZombie("npc_behind_hostile", -6, 0)
        liveZombies["npc_front_hostile"] = mockZombie("npc_front_hostile", 8, 0)

        local foundNpcEnemy = PNC.Perception.FindNearestEnemyNPC(npc1, 16, nil)
        T.equal(foundNpcEnemy and foundNpcEnemy.id, "npc_front_hostile",
            "FindNearestEnemyNPC must prefer in-cone front hostile over behind hostile")

        local function mockPlayer(name, oid, x, y)
            return {
                isAlive = function() return true end,
                isDead = function() return false end,
                getOnlineID = function() return oid end,
                getUsername = function() return name end,
                getX = function() return x end,
                getY = function() return y end,
                getZ = function() return 0 end,
            }
        end

        players = {
            mockPlayer("player_behind", 1, -5, 0),
            mockPlayer("player_front", 2, 9, 0),
        }
        local foundPlayer = PNC.Perception.FindNearestEnemyPlayer(npc1, 16)
        T.truthy(foundPlayer and foundPlayer.username == "player_front",
            "FindNearestEnemyPlayer must skip behind player outside cone and select in-cone player")

        -- 2. Subsystem pumps in FinishTick (only calls PumpLOSQueue when HasPendingLOS() == true)
        PNC.Server = {
            Internal = {
                TimingNow = function() return now end,
            },
        }
        T.load("ProjectHoomans", "server", "PNC/Server/Server/PNC_Server_SubsystemPumps.lua")
        local queuePumps, sweepTimeouts, sweepLeases = 0, 0, 0
        local pendingLos = false
        local realPerceptionSvc = PNC.PerceptionService
        local realHasPending = realPerceptionSvc.HasPendingLOS
        realPerceptionSvc.HasPendingLOS = function() return pendingLos end
        realPerceptionSvc.PumpLOSQueue = function() queuePumps = queuePumps + 1 end
        PNC.DialogueMicroBeatDirector = {
            SweepTimeouts = function() sweepTimeouts = sweepTimeouts + 1 end,
        }
        PNC.JointSceneLease = {
            SweepExpired = function() sweepLeases = sweepLeases + 1 end,
        }
        PNC.Server.Internal.FinishTick(now)
        T.equal(queuePumps, 0, "FinishTick must skip PumpLOSQueue when HasPendingLOS is false")
        T.equal(sweepTimeouts, 1, "FinishTick must sweep dialogue timeouts")
        T.equal(sweepLeases, 1, "FinishTick must sweep expired joint scene leases")
        pendingLos = true
        PNC.Server.Internal.FinishTick(now + 10)
        T.equal(queuePumps, 1, "FinishTick must pump LOS queue when HasPendingLOS is true")
        realPerceptionSvc.HasPendingLOS = realHasPending
        PNC.DialogueMicroBeatDirector = nil
        PNC.JointSceneLease = nil

        -- 3. Live combat debug cone payload + DebugText overlay lines
        T.load("ProjectHoomans", "server", "PNC/Agitation/PNC_AgitationService.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Visuals/PNC_SecondaryChannel.lua")
        PNC.PerceptionService.RecordClue(npc1, { kind = "sound", x = 4, y = 2, z = 0, confidence = 0.8 }, now)
        local okAg = PNC.AgitationService.ApplyTrigger(npc1, "weapon_draw", "debug_player", now)
        T.truthy(okAg, "ApplyTrigger weapon_draw must update NPC agitation")
        PNC.SecondaryChannel.SetAlertLevel(npc1, "alert")

        T.load("ProjectHoomans", "shared", "PNC/Core/Networking/NetworkSnapshots/PNC_NetworkSnapshots_CombatDebugState_AttackPayload.lua")
        local dbgPayload = PNC.Network.Internal.SnapshotParts.BuildCombatDebugAttackPayload({
            record = npc1,
            runtime = npc1.runtime,
            now = now,
            aim = {},
            tactical = {},
            fireLane = {},
            retreat = {},
            defense = {},
            combat = {},
            firearmState = {},
        })
        T.truthy(type(dbgPayload) == "table", "BuildCombatDebugAttackPayload must return table")
        T.equal(dbgPayload.perceptionProfileId, "profile.colonist_default")
        T.truthy((tonumber(dbgPayload.coneRadius) or 0) > 0, "live coneRadius must populate from compiled profile")
        T.truthy((tonumber(dbgPayload.coneHalfAngleDegrees) or 0) > 0, "live coneHalfAngleDegrees must populate from compiled profile")
        T.truthy((tonumber(dbgPayload.peripheralRadius) or 0) >= 2.0, "peripheralRadius must populate")
        T.truthy((tonumber(dbgPayload.coneRejectedCount) or 0) >= 6, "coneRejectedCount must project to attack payload")
        T.truthy((tonumber(dbgPayload.clueCount) or 0) >= 1, "clueCount must project to client debug overlay")
        T.equal(dbgPayload.agitationStage, "wary")
        T.equal(dbgPayload.secondaryAlertLevel, "alert")

        PNC.NameplateDebug = PNC.NameplateDebug or {}
        PNC.NameplateRenderer = {
            Internal = {
                Rounded = function(v)
                    if v == nil then return "-" end
                    return tostring(math.floor(tonumber(v) * 10 + 0.5) / 10)
                end,
            },
        }
        T.load("ProjectHoomans", "client", "PNC/UI/Nameplates/NameplateRenderer/PNC_NameplateRenderer_DebugText.lua")
        local visionLines = PNC.NameplateRenderer.BuildVisionDebugLines(dbgPayload)
        T.equal(#visionLines, 2, "BuildVisionDebugLines must emit VISION and REACT lines")
        T.contains(visionLines[1], "VISION profile.colonist_default")
        T.contains(visionLines[2], "REACT ag=wary(28)")
        local combatLines = PNC.NameplateRenderer.BuildCombatDebugLines(dbgPayload)
        local joinedCombat = table.concat(combatLines, "\n")
        T.contains(joinedCombat, "VISION profile.colonist_default")
        T.contains(joinedCombat, "REACT ag=wary(28)")

        -- 4. Unified AI Debug Lab server service actions, snapshot, & Singleplayer local dispatch
        T.load("ProjectHoomans", "server", "PNC/ConvoEngine/Social/PNC_JointSceneLeaseService.lua")
        T.load("ProjectHoomans", "server", "PNC/ConvoEngine/Social/PNC_DialogueMicroBeatDirector.lua")
        T.load("ProjectHoomans", "server", "PNC/Tasking/PNC_UnifiedAIDebugService.lua")

        local snap = PNC.UnifiedAIDebugService.BuildSnapshot("npc_1")
        T.truthy(snap and snap.selected and snap.selected.id == "npc_1", "BuildSnapshot must return selected NPC detail")
        T.equal(snap.selected.perceptionProfileId, "profile.colonist_default")
        T.truthy((snap.selected.coneRejectedCount or 0) >= 6, "BuildSnapshot must surface coneRejectedCount")
        T.contains(snap.globals.workReconcilers, "farming")

        local snapAfterExplosion, stExp = PNC.UnifiedAIDebugService.PerformAction(nil, {
            debugAction = "emit_explosion",
            npcId = "npc_1",
        })
        T.contains(stExp, "explosion:")
        T.truthy((snapAfterExplosion.globals.shockBusStats.emitted or 0) >= 1, "ShockBus emission counter must increment")

        local _, stSound = PNC.UnifiedAIDebugService.PerformAction(nil, {
            debugAction = "emit_suspicious_sound",
            npcId = "npc_1",
        })
        T.contains(stSound, "world_sound:")

        local _, stScene = PNC.UnifiedAIDebugService.PerformAction(nil, {
            debugAction = "trigger_copresence",
            npcId = "npc_1",
        })
        T.contains(stScene, "scene:")

        local snapAfterMixin, stMixin = PNC.UnifiedAIDebugService.PerformAction(nil, {
            debugAction = "inject_mixin",
            npcId = "npc_1",
        })
        T.contains(stMixin, "mixin:")
        T.truthy(snapAfterMixin.selected.dialogueSceneId ~= nil, "dialogueSceneId must remain active after low mixin")

        -- Verify Singleplayer local dispatch handler in PNC_ClientActions_Debug_State.lua
        local receivedUiSnap = nil
        PNC.UnifiedAIDebugUI = {
            ReceiveSnapshot = function(s) receivedUiSnap = s end,
        }
        local debugHandlers = T.load("ProjectHoomans", "client",
            "PNC/Networking/ClientActions/PNC_ClientActions_Debug_State.lua")
        T.truthy(type(debugHandlers.unified_ai_debug_action) == "function",
            "PNC_ClientActions_Debug_State must export unified_ai_debug_action")
        local okDispatch, reasonDispatch = debugHandlers.unified_ai_debug_action(nil, {
            debugAction = "emit_gunfire",
            npcId = "npc_1",
        })
        T.truthy(okDispatch, "Singleplayer local dispatch unified_ai_debug_action must succeed")
        T.contains(reasonDispatch, "gunfire:")
        T.truthy(PNC.Network.ClientState.unifiedAIDebugAuthorized == true,
            "unifiedAIDebugAuthorized must be true after SP dispatch")
        T.truthy(PNC.Network.ClientState.unifiedAIDebug ~= nil,
            "ClientState.unifiedAIDebug must be updated after SP dispatch")
        T.equal(PNC.Network.ClientState.lastUnifiedAIDebugReceiveAt, now)
        T.truthy(receivedUiSnap ~= nil,
            "UnifiedAIDebugUI.ReceiveSnapshot must be invoked on SP dispatch")

        local snapCleared, stClear = PNC.UnifiedAIDebugService.PerformAction(nil, {
            debugAction = "clear_npc_ai",
            npcId = "npc_1",
        })
        T.equal(stClear, "cleared:npc_1")
        T.equal(snapCleared.selected.agitationStage, "calm")
        T.equal(snapCleared.selected.clueCount, 0)
        T.equal(snapCleared.selected.dialogueSceneId, nil)

        do
            -- Verify overlay detail mode cycling, thick stroke cones, warning links, and Lab test_warn_allies.
            local thickCalls = 0
            isoToScreenX = function(_, x, y) return (x - y) * 32 end
            isoToScreenY = function(_, x, y, z) return (x + y) * 16 - (z or 0) * 96 end
            getTextManager = function()
                return {
                    getFontHeight = function() return 12 end,
                    MeasureStringX = function(_, _, text) return #tostring(text or "") * 6 end,
                }
            end
            T.stubClientUI()
            PsychopatzCore = PsychopatzCore or {}
            PsychopatzCore.Settings = {
                Open = function(_, spec)
                    local values = {}
                    for k, v in pairs((spec and spec.defaults) or {}) do values[k] = v end
                    return {
                        values = values,
                        Get = function(_, k, fb) return values[k] == nil and fb or values[k] end,
                        Set = function(_, k, v) values[k] = v end,
                    }
                end,
            }
            PNC.Nameplates = PNC.Nameplates or {}
            PNC.Translation = PNC.Translation or { GetKey = function(_, fb) return fb end }
            local drawnText = {}
            PNC.NameplatePresentation = PNC.NameplatePresentation or {}
            PNC.NameplatePresentation.Fonts = PNC.NameplatePresentation.Fonts or { debug = "Small" }
            PNC.NameplatePresentation.DrawOutlinedText = function(_, text)
                drawnText[#drawnText + 1] = tostring(text)
            end
            PNC.NameplateRenderer = PNC.NameplateRenderer or { Internal = {} }
            T.load("ProjectHoomans", "client", "PNC/UI/PNC_Nameplates_Settings.lua")
            T.load("ProjectHoomans", "client", "PNC/UI/PNC_Nameplates_OverlayToggles.lua")
            T.load("ProjectHoomans", "client", "PNC/UI/Nameplates/NameplateRenderer/PNC_NameplateRenderer_WorldPrimitives.lua")
            T.load("ProjectHoomans", "client", "PNC/UI/Nameplates/NameplateRenderer/PNC_NameplateRenderer_DebugText.lua")
            T.load("ProjectHoomans", "client", "PNC/UI/Nameplates/NameplateRenderer/PNC_NameplateRenderer_CombatDebug.lua")
            T.load("ProjectHoomans", "client", "PNC/UI/Nameplates/NameplateRenderer/PNC_NameplateRenderer_CombatDebug_Render.lua")

            local np = PNC.Nameplates
            T.equal(np.GetCombatDebugDetailMode(), "cones", "default combat debug detail mode must be cones")
            T.equal(np.CycleCombatDebugDetailMode(), "compact", "cycle 1 -> compact")
            T.equal(np.CycleCombatDebugDetailMode(), "full", "cycle 2 -> full")
            T.equal(np.CycleCombatDebugDetailMode(), "cones", "cycle 3 -> cones")

            local renderer = PNC.NameplateRenderer
            local origThick = renderer.Internal and renderer.Internal.DrawWorldThickLine
            T.truthy(type(origThick) == "function", "DrawWorldThickLine must be installed")
            renderer.Internal.DrawWorldThickLine = function(...)
                thickCalls = thickCalls + 1
                return origThick(...)
            end

            local textSpyCalls = {}
            local origBuildVision = renderer.BuildVisionDebugLines
            renderer.BuildVisionDebugLines = function(...)
                local out = origBuildVision(...)
                textSpyCalls[#textSpyCalls + 1] = out
                return out
            end

            local lineCalls, shadowLineCalls = 0, 0
            local rectCalls = 0
            local manager = {
                playerIndex = 0, x = 0, y = 0,
                drawLine2 = function(_, _, _, _, _, _, r, g, b)
                    lineCalls = lineCalls + 1
                    if r == 0 and g == 0 and b == 0 then
                        shadowLineCalls = shadowLineCalls + 1
                    end
                end,
                drawRect = function() rectCalls = rectCalls + 1 end,
            }
            local function mkZombie(x, y)
                return {
                    isDead = function() return false end,
                    getX = function() return x end,
                    getY = function() return y end,
                    getZ = function() return 0 end,
                    getForwardDirection = function() return { getX = function() return 1 end, getY = function() return 0 end } end,
                }
            end
            local entryA = {
                uuid = "dbg-a",
                zombie = mkZombie(10, 10),
                snapshot = {
                    id = "dbg-a",
                    attackMode = true,
                    combatDebugState = {
                        coneRadius = 12,
                        coneHalfAngleDegrees = 55,
                        agitationStage = "alerted",
                        secondaryAlertLevel = "tense",
                        warnedBy = "dbg-b",
                        warningLink = {
                            kind = "zombie", role = "recipient", actorId = "dbg-b",
                            x = 14, y = 10, z = 0, at = 1000, expiresAt = 3500,
                        },
                        target = { kind = "zombie", id = "z1", x = 15, y = 10, z = 0, visible = true },
                    },
                },
            }
            local entryB = {
                uuid = "dbg-b",
                zombie = mkZombie(12, 10),
                snapshot = {
                    id = "dbg-b",
                    combatDebugState = {
                        coneRadius = 10,
                        coneHalfAngleDegrees = 55,
                    },
                },
            }

            -- In "cones" mode with dbg-a selected, only dbg-a gets vision debug text.
            np.SetCombatDebugDetailMode("cones")
            PNC.Network = PNC.Network or {}
            PNC.Network.ClientState = { unifiedAIDebug = { selectedId = "dbg-a" } }
            local settings = { combatDebugDetailMode = np.GetCombatDebugDetailMode() }
            local renderState = { usedLabelRects = {} }
            lineCalls, shadowLineCalls, textSpyCalls, drawnText = 0, 0, {}, {}
            renderer.RenderCombatDebug(manager, entryA, settings, renderState)
            renderer.RenderCombatDebug(manager, entryB, settings, renderState)
            T.truthy(shadowLineCalls > 0 and lineCalls > 40 and lineCalls < 200,
                "combat overlay should draw thick dark-backed strokes for cones, rings, and warning link efficiently")
            T.equal(#textSpyCalls, 1, "cones mode must render detailed text only for focused NPC")
            T.truthy(rectCalls > 0, "combat text backdrop drawRect must be rendered")

            np.SetCombatDebugDetailMode("full")
            settings.combatDebugDetailMode = "full"
            textSpyCalls = {}
            renderer.RenderCombatDebug(manager, entryA, settings, { usedLabelRects = {} })
            renderer.RenderCombatDebug(manager, entryB, settings, { usedLabelRects = {} })
            T.equal(#textSpyCalls, 2, "full mode draws full debug/vision text for both NPCs")
            np.SetCombatDebugDetailMode("cones")

            -- Verify UnifiedAIDebugService test_warn_allies action triggers warning and telemetry.
            if PNC.Perception and PNC.Perception.PublishAllyThreatWarning then
                local npcA = { id = "dbg-a", name = "Alpha", x = 10, y = 10, z = 0, alive = true, factionID = "survivors", runtime = { facingDirX = 1, facingDirY = 0 } }
                local npcB = { id = "dbg-b", name = "Bravo", x = 12, y = 10, z = 0, alive = true, factionID = "survivors", runtime = {} }
                PNC.Registry = PNC.Registry or { Data = {} }
                PNC.Registry.Data = { ["dbg-a"] = npcA, ["dbg-b"] = npcB }
                PNC.Registry.Get = function(id) return PNC.Registry.Data[tostring(id)] end
                PNC.Registry.ForEachLive = function(cb)
                    for _, rec in pairs(PNC.Registry.Data) do cb(rec) end
                end
                PNC.UnifiedAIDebugService = PNC.UnifiedAIDebugService
                    or T.load("ProjectHoomans", "server", "PNC/Tasking/PNC_UnifiedAIDebugService.lua")
                local snap, status = PNC.UnifiedAIDebugService.PerformAction(nil, {
                    debugAction = "test_warn_allies",
                    npcId = "dbg-a",
                })
                T.contains(status, "warn_allies:", "UnifiedAI test_warn_allies must report warned count")
                T.truthy(snap and snap.globals and snap.globals.allyWarningStats,
                    "UnifiedAI snapshot must expose allyWarningStats")
            end
        end
    end)

    T.test("unified_pathing_and_zombie_pursuit", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local clockMs = 1000
        PNC = {
            Const = {
                PRESENCE_LIVE = "live",
                ZOMBIE_AGGRO_ASTAR_PER_SEC = 16,
                ZOMBIE_AGGRO_ASTAR_BURST = 2,
                ZOMBIE_AGGRO_ASTAR_INFLIGHT_MAX = 4,
                ZOMBIE_AGGRO_FINDER_DEDUP_TILES = 2.0,
                ZOMBIE_AGGRO_STALL_MS = 2500,
                ZOMBIE_NPC_PATH_REFRESH_MS = 500,
            },
            Core = {
                Now = function() return clockMs end,
                DistanceSq = function(x1, y1, x2, y2)
                    local dx, dy = x2 - x1, y2 - y1
                    return (dx * dx) + (dy * dy)
                end,
                IsClientOnly = function() return true end,
            },
            PerformanceScalingDiagnostics = {
                Increment = function() end,
            },
        }

        -- 1. ZombieAggro.PathPolicy + RequestCoordinatePath (pathToSound)
        T.load("ProjectHoomans", "shared", "PNC/Core/Zombies/PNC_ZombieAggro_Update_Core.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Zombies/PNC_ZombieAggro_PathPolicy.lua")

        local ZombieAggro = PNC.ZombieAggro
        local Policy = ZombieAggro.PathPolicy
        Policy.Reset()

        local pathStateSingleton = { name = "PathFindState" }
        PathFindState = { instance = function() return pathStateSingleton end }

        local function makeMockZombie(x, y, z, inPathState)
            local vars = { bPathfind = false }
            local locCalls = {}
            local cancels, resets, stateChanges = 0, 0, 0
            local modData = {}
            local targetX, targetY, targetZ = x, y, z
            local action = inPathState and "pathfind" or "idle"
            local currentState = inPathState and pathStateSingleton or nil
            local behavior = {
                getTargetX = function() return targetX end,
                getTargetY = function() return targetY end,
                getTargetZ = function() return targetZ end,
                cancel = function() cancels = cancels + 1 end,
                reset = function() resets = resets + 1 end,
                pathToLocationF = function(_, fx, fy, fz)
                    locCalls[#locCalls + 1] = { x = fx, y = fy, z = fz }
                    targetX, targetY, targetZ = fx, fy, fz
                end,
            }
            return {
                locCalls = locCalls,
                modData = modData,
                getCancels = function() return cancels end,
                getResets = function() return resets end,
                getStateChanges = function() return stateChanges end,
                setAction = function(_, a) action = a end,
                setPos = function(_, nx, ny, nz) x, y, z = nx, ny, nz end,
                setFinderTarget = function(_, fx, fy, fz) targetX, targetY, targetZ = fx, fy, fz end,
                getX = function() return x end,
                getY = function() return y end,
                getZ = function() return z end,
                isDead = function() return false end,
                getModData = function() return modData end,
                getActionStateName = function() return action end,
                getCurrentState = function() return currentState end,
                changeState = function(_, s) currentState = s; stateChanges = stateChanges + 1 end,
                getPathFindBehavior2 = function() return behavior end,
                setVariable = function(_, k, v) vars[k] = v end,
                getVariableBoolean = function(_, k) return vars[k] == true end,
                setPath2 = function() end,
            }
        end

        -- Idle zombie enters PathFindState with exact float coordinates
        local zWalk = makeMockZombie(10, 10, 0, false)
        local okWalk, apiWalk = ZombieAggro.RequestCoordinatePath(zWalk, 14.4, 12.7, 0)
        T.truthy(okWalk, "RequestCoordinatePath should succeed")
        T.equal(apiWalk, "behavior2_pathfind_state", "should use PathFindState")
        T.equal(#zWalk.locCalls, 1, "pathToLocationF should be invoked once")
        T.near(zWalk.locCalls[1].x, 14.4, 0.001, "exact float x preserved")
        T.near(zWalk.locCalls[1].y, 12.7, 0.001, "exact float y preserved")
        T.equal(zWalk.getStateChanges(), 1, "enters PathFindState from idle")
        T.equal(Policy.State.inflightCount, 1, "tracks inflight A* zombie")

        -- Already in PathFindState: seamless update without cancel/reset or state churn
        local zPath = makeMockZombie(10, 10, 0, true)
        local okPath, apiPath = ZombieAggro.RequestCoordinatePath(zPath, 14.2, 12.1, 1)
        T.truthy(okPath, "seamless PathFindState update should succeed")
        T.equal(apiPath, "behavior2_pathfind_state", "stays on PathFindState")
        T.equal(zPath.getCancels(), 0, "must not cancel active PathFindState")
        T.equal(zPath.getResets(), 0, "must not reset active PathFindState")
        T.equal(zPath.getStateChanges(), 0, "must not re-enter PathFindState")
        T.equal(Policy.State.inflightCount, 2, "inflight tracks second zombie")

        -- Finder deduplication skips repath when already heading near target on same floor
        zPath:setAction("pathfind")
        T.truthy(
            Policy.IsFinderNearGoal(zPath, 15.0, 12.5, 1),
            "finder already near goal should deduplicate"
        )
        T.falsy(
            Policy.IsFinderNearGoal(zPath, 15.0, 12.5, 0),
            "different floor must not deduplicate"
        )

        -- Regression: distant player spotted (turnalerted / far lunge) must not steal
        -- a zombie that is leased to chase a nearby NPC, while close-range attack yields.
        T.load("ProjectHoomans", "shared", "PNC/Core/Zombies/PNC_ZombieAggro_State_Pursuit.lua")
        local PursuitInternal = PNC.ZombieAggro.Internal
        instanceof = function(obj, cls) return type(obj) == "table" and obj._cls == cls end
        local farPlayer = { _cls = "IsoPlayer", getX = function() return 20 end, getY = function() return 10 end, isDead = function() return false end }
        local closePlayer = { _cls = "IsoPlayer", getX = function() return 11 end, getY = function() return 10 end, isDead = function() return false end }
        local leasedZ = {
            x = 10, y = 10, z = 0, target = farPlayer, action = "turnalerted",
            modData = { PNC_ZombiePursuitOwner = "ProjectHoomans", PNC_ZombiePursuitUntil = 9000 },
            getX = function(self) return self.x end,
            getY = function(self) return self.y end,
            getZ = function(self) return self.z end,
            getTarget = function(self) return self.target end,
            getActionStateName = function(self) return self.action end,
            getModData = function(self) return self.modData end,
        }
        T.falsy(
            PursuitInternal.ShouldYieldToNativePlayerAttack(leasedZ, 2000),
            "turnalerted on distant player must not abort NPC pursuit"
        )
        leasedZ.action = "lunge"
        T.falsy(
            PursuitInternal.ShouldYieldToNativePlayerAttack(leasedZ, 2000),
            "distant lunge (>2.5 tiles) while leased to NPC must not steal zombie"
        )
        leasedZ.target = closePlayer
        T.falsy(
            PursuitInternal.ShouldYieldToNativePlayerAttack(leasedZ, 2000),
            "merely walking near an NPC-leased zombie must not steal it without attacking"
        )
        leasedZ.getAttackedBy = function() return closePlayer end
        T.truthy(
            PursuitInternal.ShouldYieldToNativePlayerAttack(leasedZ, 2000),
            "player attacking/shoving an NPC-leased zombie must organically draw aggro"
        )
        leasedZ.getAttackedBy = function() return nil end
        leasedZ.modData = {}
        leasedZ.target = farPlayer
        T.falsy(
            PursuitInternal.ShouldYieldToNativePlayerAttack(leasedZ, 2000),
            "distant lunge (>2.5 tiles) on unleased zombie must still allow closer NPC acquisition"
        )
        leasedZ.target = closePlayer
        T.truthy(
            PursuitInternal.ShouldYieldToNativePlayerAttack(leasedZ, 2000),
            "close-range lunge (<=2.5 tiles) on unleased zombie yields to player"
        )

        -- Velocity lead prediction (same floor, moving away)
        local leadData = {}
        local lx1, ly1 = Policy.ComputeLeadGoal(leadData, 10, 10, 0, 15, 10, 0, 1000)
        T.near(lx1, 15, 0.001, "first sample has no lead")
        local lx2, ly2 = Policy.ComputeLeadGoal(leadData, 10, 10, 0, 17, 10, 0, 1500)
        T.near(lx2, 19, 0.001, "500ms lead capped at +2 tiles")
        T.near(ly2, 10, 0.001, "y unchanged")

        -- Progress & exponential stall backoff
        local progData = {}
        T.falsy(Policy.UpdateProgress(zWalk, progData, 1000), "initial sample not stalled")
        T.truthy(Policy.UpdateProgress(zWalk, progData, 3600), "no movement for 2.6s is stalled")
        local wait1 = Policy.ComputeRepathCooldown(progData, true, false)
        local wait2 = Policy.ComputeRepathCooldown(progData, true, false)
        T.truthy(wait2 > wait1, "stall backoff should grow exponentially")
        zWalk:setPos(11, 10, 0)
        T.falsy(Policy.UpdateProgress(zWalk, progData, 4000), "moving resets stall")
        T.equal(progData.PNC_AggroBackoffMs, nil, "moving clears backoff")

        -- Token bucket caps burst
        Policy.Reset()
        T.truthy(Policy.ConsumeToken(2000), "burst token 1")
        T.truthy(Policy.ConsumeToken(2000), "burst token 2")
        T.falsy(Policy.ConsumeToken(2000), "burst token 3 denied")

        -- 2. NPC FloorAssist: standable floor snapping, refusal cache, two-stage stair assist
        T.load("ProjectHoomans", "shared", "PNC/Core/Pathing/PNC_EnginePathPlanner/PNC_EnginePathPlanner_FloorAssist.lua")
        local FloorInternal = PNC.EnginePathPlanner.Internal

        local grid = {}
        local function key(x, y, z) return tostring(x) .. "," .. tostring(y) .. "," .. tostring(z) end
        local function makeSq(x, y, z, solid, free, stairs, building)
            local sq = {
                getX = function() return x end,
                getY = function() return y end,
                getZ = function() return z end,
                TreatAsSolidFloor = function() return solid == true end,
                isFree = function() return free ~= false end,
                HasStairs = function() return stairs == true end,
                getBuilding = function() return building end,
            }
            grid[key(x, y, z)] = sq
            return sq
        end

        getCell = function()
            return {
                getGridSquare = function(_, x, y, z)
                    return grid[key(math.floor(x), math.floor(y), math.floor(z))]
                end,
            }
        end

        local house = { id = "house1" }
        makeSq(20, 20, 1, false, true, false, house) -- air on z=1
        makeSq(21, 20, 1, true, true, false, house)  -- solid floor 1 tile away
        local snapped, didSnap = FloorInternal.SnapToStandableGoal({ x = 20.5, y = 20.5, z = 1 })
        T.truthy(didSnap, "air square on z=1 should snap to solid floor")
        T.near(snapped.x, 21.5, 0.001, "snapped x")
        T.near(snapped.y, 20.5, 0.001, "snapped y")

        makeSq(50, 50, 2, false, true, false, house) -- isolated air on z=2
        local noFloor, noFloorReason = FloorInternal.SnapToStandableGoal({ x = 50.5, y = 50.5, z = 2 })
        T.equal(noFloor, nil, "isolated air on z=2 must be refused")
        T.equal(noFloorReason, "target_no_solid_floor", "refusal reason matches")

        -- TTL goal-refusal cache
        local rec = { id = "npc1", runtime = {} }
        FloorInternal.RefuseGoal(rec, { x = 50.5, y = 50.5, z = 2 }, 1000, 10000, "target_no_solid_floor")
        local refusedNow = FloorInternal.IsGoalRefused(rec, { x = 50.8, y = 50.2, z = 2 }, 5000)
        local refusedLater = FloorInternal.IsGoalRefused(rec, { x = 50.8, y = 50.2, z = 2 }, 12000)
        T.truthy(refusedNow, "goal refused within TTL")
        T.falsy(refusedLater, "goal refusal expires after TTL")

        -- Two-stage stair assist
        makeSq(15, 10, 0, true, true, true, house) -- stair on z=0
        local npcBody = {
            x = 10.5, y = 10.5, z = 0,
            getX = function(self) return self.x end,
            getY = function(self) return self.y end,
            getZ = function(self) return self.z end,
        }
        local stage1, stage1Name = FloorInternal.ResolveFloorTransitionTarget(
            rec, npcBody, { x = 21.5, y = 20.5, z = 1 }, 1000
        )
        T.equal(stage1Name, "stair_approach", "far from stairs should stage stair_approach")
        T.near(stage1.x, 15.5, 0.001, "stage1 targets stair x")
        T.equal(stage1.z, 0, "stage1 stays on current floor")

        npcBody.x, npcBody.y = 15.2, 10.4
        local stage2, stage2Name = FloorInternal.ResolveFloorTransitionTarget(
            rec, npcBody, { x = 21.5, y = 20.5, z = 1 }, 1500
        )
        T.equal(stage2Name, "stair_traverse", "at stairs should stage stair_traverse")
        T.equal(stage2.z, 1, "stage2 targets upper floor")

        -- 3. MP ClientNativePathController seamless retarget (no cancel/reset mid-stride)
        local pathStateInstance = { name = "PathFindState" }
        PathFindState = { instance = function() return pathStateInstance end }
        PNC.ClientPresenceSync = {
            Internal = {
                NativePathController = {
                    BeginMovementLease = function() end,
                    LogState = function() end,
                    DescribeBody = function() return "" end,
                },
            },
        }
        T.load("ProjectHoomans", "client", "PNC/PresenceSync/ClientNativePathController/PNC_ClientNativePathController_Request.lua")
        local submitPathRequest = PNC.ClientPresenceSync.Internal.NativePathController.SubmitPathRequest

        local cancels, resets, directCalls, stateChanges = 0, 0, 0, 0
        local mpBehavior = {
            started = true,
            hasStartedMoving = function(self) return self.started end,
            getIsCancelled = function() return false end,
            cancel = function() cancels = cancels + 1 end,
            reset = function() resets = resets + 1 end,
            pathToLocationF = function() directCalls = directCalls + 1 end,
        }
        local mpBody = {
            getX = function() return 10 end,
            getY = function() return 10 end,
            getZ = function() return 0 end,
            getCurrentState = function() return pathStateInstance end,
            setVariable = function() end,
            changeState = function() stateChanges = stateChanges + 1 end,
            pathToLocationF = function() end,
        }
        local mpState = { owned = true, failed = false, requestKey = "old" }
        submitPathRequest({}, mpBody, mpState, { x = 18, y = 12, z = 0, revision = 2 }, "new", mpBehavior, 2000)
        T.equal(cancels, 0, "seamless MP retarget must not cancel active path")
        T.equal(resets, 0, "seamless MP retarget must not reset active path")
        T.equal(directCalls, 1, "seamless MP retarget updates Behavior2 directly")
        T.equal(stateChanges, 0, "already in PathFindState avoids redundant state change")
    end)

    T.test("zombie_aggro_budget", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "shared", "PNC/Core/")
        local now = 1000

        PNC = {
            Const = {
                PRESENCE_LIVE = "live",
                ZOMBIE_AGGRO_RADIUS = 12,
                ZOMBIE_AGGRO_ACTIVE_REFRESH_MS = 250,
                ZOMBIE_AGGRO_ACTIVE_TTL_MS = 1500,
                ZOMBIE_AGGRO_MAX_PER_TICK = 10,
                ZOMBIE_AGGRO_PATH_REQUESTS_PER_TICK = 3,
                ZOMBIE_NPC_AGGRO_LEASE_MS = 1000,
            },
            Core = {
                Now = function() return now end,
                GenerateID = function() return "unused" end,
                DistanceSq = function(x1, y1, x2, y2)
                    local dx = x2 - x1
                    local dy = y2 - y1
                    return dx * dx + dy * dy
                end,
                IsManagedNPCBody = function() return false end,
            },
            Sandbox = {
                CanZombieTargetRecord = function() return true end,
            },
            Stealth = {},
            Registry = {
                ForEachLive = function() end,
                GetLiveZombie = function() return nil end,
                Get = function() return nil end,
            },
            SpatialIndex = {
                QueryZombies = function() return {} end,
                QueryNPCs = function() return {} end,
            },
        }

        T.load(ROOT .. "Zombies/PNC_ZombieAggro_State.lua")
        T.load(ROOT .. "Zombies/PNC_ZombieAggro_ActiveSet.lua")

        local zombies = {}
        for i = 1, 100 do
            zombies[i] = {
                isDead = function() return false end,
                getSquare = function() return true end,
                getX = function() return 0 end,
                getY = function() return 0 end,
                getZ = function() return 0 end,
                getModData = function(self)
                    self.data = self.data or { PNC_ZombieID = "z_" .. tostring(i) }
                    return self.data
                end,
            }
            T.truthy(PNC.ZombieAggro.Activate(zombies[i], now, "test"),
                "failed to activate zombie")
        end

        local processed = 0
        local pathRequests = 0
        local first = PNC.ZombieAggro.PumpActiveSet(now, function()
            processed = processed + 1
            if PNC.ZombieAggro.ConsumePathRequestBudget() then
                pathRequests = pathRequests + 1
            end
        end)
        T.truthy(first == 10 and processed == 10,
            "active aggro processing exceeded its per-tick budget")
        T.truthy(pathRequests == 3,
            "zombie pursuit path budget was not enforced")

        local second = PNC.ZombieAggro.PumpActiveSet(now, function()
            processed = processed + 1
        end)
        T.truthy(second == 10 and processed == 20,
            "active aggro cursor did not continue through the bounded set")

        now = 3000
        local expired = PNC.ZombieAggro.PumpActiveSet(now, function()
            error("expired zombie was processed")
        end)
        T.truthy(expired == 0, "expired active zombies were retained")
    end)

    T.test("zombie_aggro_player_stealth_detection", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "shared" } })

        local currentTarget
        local playerVisible = false
        local players = {}

        local function makePlayer(x, sneaking)
            return {
                getX = function() return x end,
                getY = function() return 0 end,
                getZ = function() return 0 end,
                isDead = function() return false end,
                isSneaking = function() return sneaking end,
            }
        end

        local sneakingPlayer = makePlayer(2, true)
        local closeSneakingPlayer = makePlayer(1, true)
        local distantVisibleSneakingPlayer = makePlayer(11, true)
        local walkingPlayer = makePlayer(3, false)
        local zombie = {
            getX = function() return 0 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
            getTarget = function() return currentTarget end,
            CanSee = function() return playerVisible end,
        }

        PNC = {
            Core = {
                ForEachPlayer = function(callback)
                    for index = 1, #players do
                        callback(players[index])
                    end
                end,
            },
            Const = {},
            Registry = {},
            Sandbox = {},
            Stealth = {},
            ZombieAggro = { Internal = {} },
        }

        instanceof = function(value, className)
            return className == "IsoPlayer" and value ~= nil
        end

        T.load("ProjectHoomans", "shared", "PNC/Core/Zombies/PNC_ZombieAggro_State.lua")

        players = { sneakingPlayer }
        local target = PNC.ZombieAggro.Internal.findNearestLivePlayer(zombie, 12)
        T.equal(target, nil,
            "an undetected sneaking player was incorrectly offered as a zombie target")

        playerVisible = true
        target = PNC.ZombieAggro.Internal.findNearestLivePlayer(zombie, 12)
        T.equal(target, sneakingPlayer,
            "a sneaking player detected by the zombie was not offered as a target")

        players = { distantVisibleSneakingPlayer }
        target = PNC.ZombieAggro.Internal.findNearestLivePlayer(zombie, 12)
        T.equal(target, distantVisibleSneakingPlayer,
            "a visible sneaking player outside the stealth-break radius was filtered")

        playerVisible = false
        players = { closeSneakingPlayer }
        target = PNC.ZombieAggro.Internal.findNearestLivePlayer(zombie, 12)
        T.equal(target, closeSneakingPlayer,
            "a sneaking player in direct contact was incorrectly hidden from the zombie")

        players = { walkingPlayer }
        target = PNC.ZombieAggro.Internal.findNearestLivePlayer(zombie, 12)
        T.equal(target, walkingPlayer,
            "a non-sneaking player was incorrectly filtered from zombie targeting")

        players = { sneakingPlayer }
        currentTarget = sneakingPlayer
        target = PNC.ZombieAggro.Internal.findNearestLivePlayer(zombie, 12)
        T.equal(target, sneakingPlayer,
            "the zombie dropped its already-established native player target")
    end)

    T.test("zombie_aggro_stealth_suppression", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "PsychopatzCore", "shared" }, { "ProjectHoomans", "shared" } })

        local now = 1000
        local target
        local noLungeAttack
        local zombie = {
            getTarget = function() return target end,
            setTarget = function(_, value) target = value end,
            setTargetSeenTime = function() end,
            setEatBodyTarget = function() end,
            setThumpTarget = function() end,
            clearAggroList = function() end,
            setAttackedBy = function() end,
            setVariable = function(_, name, value)
                if name == "NoLungeAttack" then
                    noLungeAttack = value
                end
            end,
            getX = function() return 0 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
            isDead = function() return false end,
        }
        local npcBody = {}
        local record = { runtime = {} }

        PNC = {
            Core = {
                IsAuthority = function() return true end,
                IsManagedNPCBody = function() return false end,
                DistanceSq = function() return 100 end,
                Now = function() return now end,
            },
            Const = {
                ZOMBIE_AGGRO_RADIUS = 12,
                ZOMBIE_NPC_PATH_REFRESH_MS = 350,
                ZOMBIE_NPC_PATH_REFRESH_DISTANCE = 0.6,
                ZOMBIE_BITE_DISTANCE = 1.0,
                ZOMBIE_AGGRO_KEEP_RADIUS = 3.0,
            },
            Registry = {},
            Sandbox = {
                CanZombieTargetRecord = function() return true end,
            },
            Stealth = {
                ShouldSuppressZombieAggro = function() return true end,
                IsTravelStealthActive = function() return false end,
            },
            ZombieAggro = {
                Internal = {
                    clearZombieTarget = function(body)
                        body:setTarget(nil)
                        return true
                    end,
                    getForcedNPCBodyTarget = function()
                        return record, npcBody
                    end,
                    isManagedNPCBody = function() return false end,
                },
                ClearBiteEntryForZombie = function() end,
                ClearBiteEntriesForNPCBody = function() end,
                UpdateBiteState = function() return false end,
                RefreshActiveSet = function() end,
                PumpActiveSet = function(_, process)
                    process(zombie, now)
                    return 1
                end,
            },
        }

        PNC.CombatZombieReaction = {
            Pump = function() end,
            IsEngineHitSettling = function() return false end,
        }

        require "PNC/Core/Zombies/PNC_ZombieAggro_Update"

        PNC.ZombieAggro.Pump(now)
        T.equal(target, nil, "stealth suppression did not clear the native target")
        T.equal(noLungeAttack, true,
            "stealth suppression re-enabled native lunge attacks")
        T.equal(record.runtime.combatBlockReason, "follow_stealth_hidden",
            "stealth suppression did not record its block reason")
    end)

    T.test("zombie_aggro_stimulus", function()
        -- uses shared kernel T
        local FILE = T.path(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Zombies/PNC_ZombieAggro.lua"
        )

        local calls = {}
        local now = 1000
        local body = {
            getX = function() return 10.8 end,
            getY = function() return 20.2 end,
            getZ = function() return 0 end,
            isDead = function() return false end,
        }
        local record = {
            id = "npc-1",
            alive = true,
            presenceState = "live",
        }

        PNC = {
            Const = {
                PRESENCE_LIVE = "live",
                ZOMBIE_AGGRO_RADIUS = 14,
                ZOMBIE_NPC_STIMULUS_INTERVAL_MS = 500,
                ZOMBIE_NPC_STIMULUS_RADIUS = 72,
                ZOMBIE_NPC_STIMULUS_VOLUME = 1,
            },
            Core = {
                Now = function() return now end,
            },
            Sandbox = {
                CanZombieTargetRecord = function() return true end,
            },
            Stealth = {},
            PerformanceScalingDiagnostics = {
                Increment = function() end,
            },
            ZombieAggro = {},
        }

        WorldSoundManager = {
            instance = {
                addSound = function(
                    _, source, x, y, z, radius, volume,
                    stressHumans, zombieIgnoreDist, stressMod,
                    sourceIsZombie, doSend, remote
                )
                    calls[#calls + 1] = {
                        source = source,
                        x = x,
                        y = y,
                        z = z,
                        radius = radius,
                        volume = volume,
                        stressHumans = stressHumans,
                        zombieIgnoreDist = zombieIgnoreDist,
                        stressMod = stressMod,
                        sourceIsZombie = sourceIsZombie,
                        doSend = doSend,
                        remote = remote,
                    }
                    return {
                        radius = radius,
                        volume = volume,
                        sourceIsZombie = sourceIsZombie,
                    }
                end,
            },
        }

        isServer = function() return true end
        isClient = function() return false end
        T.load(FILE)

        T.truthy(
            PNC.ZombieAggro.Stimulus.Emit(record, body, now),
            "MP stimulus did not emit"
        )
        T.equal(#calls, 1, "MP stimulus emitted an unexpected number of sounds")
        T.equal(calls[1].source, nil, "MP stimulus used an NPC shell source")
        T.equal(calls[1].x, 10, "MP stimulus X was not grid-snapped")
        T.equal(calls[1].y, 20, "MP stimulus Y was not grid-snapped")
        T.equal(calls[1].radius, 14, "MP stimulus exceeded NPC acquisition radius")
        T.equal(calls[1].volume, 1, "MP stimulus volume was wrong")
        T.equal(calls[1].stressHumans, false, "MP stimulus stressed humans")
        T.equal(calls[1].zombieIgnoreDist, 0,
            "MP stimulus changed zombie ignore distance")
        T.equal(calls[1].stressMod, 1, "MP stimulus changed stress modifier")
        T.equal(calls[1].sourceIsZombie, false,
            "MP stimulus was marked as a zombie source")
        T.equal(calls[1].doSend, true,
            "MP stimulus did not request WorldSoundPacket replication")
        T.equal(calls[1].remote, false,
            "MP stimulus was incorrectly marked as remote")

        isServer = function() return false end
        isClient = function() return false end
        now = 2000
        PNC.ZombieAggro.Stimulus.Reset()
        T.truthy(
            PNC.ZombieAggro.Stimulus.Emit(record, body, now),
            "SP stimulus did not emit"
        )
        T.equal(#calls, 2, "SP stimulus emitted an unexpected number of sounds")
        T.equal(calls[2].doSend, false,
            "SP stimulus attempted multiplayer packet replication")
        T.equal(calls[2].sourceIsZombie, false,
            "SP stimulus was marked as a zombie source")

        -- The aggro path helper uses Behavior2 directly in every action state, so
        -- IsoZombie's guarded path wrapper cannot drop a refresh during locomotion.
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Zombies/PNC_ZombieAggro_Update.lua"
        )
        local directCalls = 0
        local wrapperCalls = 0
        local actionState = "pathfind"
        local behavior = {
            pathToLocationF = function(_, x, y, z)
                T.truthy(x == 1 and y == 2 and z == 0,
                    "Behavior2 received the wrong coordinate goal")
                directCalls = directCalls + 1
            end,
        }
        local pathZombie = {
            getActionStateName = function() return actionState end,
            getPathFindBehavior2 = function() return behavior end,
            pathToLocationF = function()
                wrapperCalls = wrapperCalls + 1
            end,
        }
        T.truthy(
            PNC.ZombieAggro.RequestCoordinatePath(pathZombie, 1, 2, 0),
            "PathFindState did not accept a coordinate goal"
        )
        T.equal(directCalls, 1,
            "PathFindState did not use the direct Behavior2 goal route")
        T.equal(wrapperCalls, 0,
            "PathFindState used the guarded IsoZombie wrapper")

        actionState = "idle"
        T.truthy(
            PNC.ZombieAggro.RequestCoordinatePath(pathZombie, 1, 2, 0),
            "idle zombie did not accept a coordinate goal")
        T.equal(directCalls, 2,
            "idle zombie did not use the direct Behavior2 route")
        T.equal(wrapperCalls, 0,
            "idle zombie used the guarded locomotion wrapper route")

        isClient = function() return true end
        now = 3000
        PNC.ZombieAggro.Stimulus.Reset()
        T.falsy(
            PNC.ZombieAggro.Stimulus.Emit(record, body, now),
            "MP client emitted an authority-only NPC stimulus"
        )
        T.equal(#calls, 2, "MP client changed the world-sound call count")
    end)

    T.test("zombie_bite_animation", function()
        -- uses shared kernel T
        local PRES_FILE = T.path("ProjectHoomans", "shared", "PNC/Core/")
            .. "Zombies/PNC_ZombieAggro_Bite/PNC_ZombieAggro_Bite_Presentation.lua"
        local FILE = T.path("ProjectHoomans", "client", "PNC/")
            .. "Networking/PNC_ClientCombatCommands.lua"
        local handlers = {}
        local now = 1000
        local npcPlayed = {}
        local zombieBumps = {}
        local variables = { bPathfind = true, bMoving = true }
        local pfbCancelled = 0
        local attacker = {
            faceThisObject = function() end,
            setBumpDone = function() end,
            setBumpFall = function() end,
            setBumpedChr = function() end,
            setPath2 = function() end,
            getPathFindBehavior2 = function()
                return { cancel = function() pfbCancelled = pfbCancelled + 1 end }
            end,
            setBumpType = function(_, value)
                zombieBumps[#zombieBumps + 1] = value
            end,
            setVariable = function(_, name, value)
                variables[name] = value
            end,
        }
        local target = {
            faceThisObject = function() end,
            isDead = function() return false end,
        }

        PNC = {
            Const = {
                CMD_ZOMBIE_REACTION = "zombie_reaction",
                CMD_ZOMBIE_BITE = "zombie_bite",
                CMD_FIREARM_SHOT = "firearm_shot",
                ZOMBIE_BITE_APPLY_DELAY_MS = 450,
                BITE_RELEASE_TIMEOUT_MS = 650,
            },
            Core = {
                Now = function() return now end,
            },
            Network = {
                ClientState = {
                    snapshots = {
                        npc_animation = { id = "npc_animation", runtime = {} },
                    },
                },
                FindZombieByOnlineID = function(id)
                    if id == 11 then return target end
                    if id == 22 then return attacker end
                    return nil
                end,
            },
            ZombieAggro = {
                BiteInternal = {},
            },
            Animation = {
                PlayBump = function(body, _, bumpType)
                    if body == target then
                        npcPlayed[#npcPlayed + 1] = bumpType
                    end
                    return true, "test"
                end,
            },
            Client = {
                Internal = {
                    RegisterServerCommand = function(command, callback)
                        handlers[command] = callback
                    end,
                },
            },
        }

        T.load(PRES_FILE)
        T.load(FILE)

        handlers.zombie_bite({
            attackerOnlineID = 22,
            targetOnlineID = 11,
            npcId = "npc_animation",
            phase = "start",
            bumpType = "PNC_ZombieBiteStart",
            npcBumpType = "PNC_NPCBiteDefended",
            attackSide = "front",
            eventSeq = 1,
        })
        T.equal(zombieBumps[1], "PNC_ZombieBiteStart",
            "client must animate wild zombie windup grab on start")
        T.equal(npcPlayed[1], "PNC_NPCBiteDefended",
            "client must animate paired NPC struggle on start")
        T.equal(variables.PNCZombieBitingNPC, true,
            "client bite replica must set PNCZombieBitingNPC gate")
        T.equal(variables.PNCActor, nil,
            "wild zombie must never be mutated with NPC-only PNCActor")
        T.equal(variables.bPathfind, false,
            "wild zombie bPathfind must clear before entering bumped")
        T.equal(variables.bMovingNetwork, nil,
            "must never write read-only Java callback variable bMovingNetwork")
        T.equal(pfbCancelled, 1,
            "wild zombie PathFindBehavior2 must cancel before entering bumped")

        now = 1450
        handlers.zombie_bite({
            attackerOnlineID = 22,
            targetOnlineID = 11,
            npcId = "npc_animation",
            phase = "impact",
            bumpType = "PNC_Bite",
            woundType = "laceration",
            npcBumpType = "PNC_NPCBiteReactFront",
            attackSide = "front",
            eventSeq = 2,
        })
        T.equal(zombieBumps[2], "PNC_Bite",
            "client must play vanilla zombie bite clip on impact")
        T.equal(npcPlayed[2], "PNC_NPCBiteReactFront",
            "client must play paired NPC bite reaction on impact")
    end)

    T.test("zombie_bite_lane", function()
        -- uses shared kernel T
        local FILE =
            T.path("ProjectHoomans", "shared", "PNC/Core/")
            .. "Zombies/PNC_ZombieAggro_Bite.lua"

        local now = 1000
        local laneClear = false
        local laneReason = "wall"
        local visibilityKind = "blocked"
        local damageCount = 0
        local bumpType = ""
        local zombiesDontAttack
        local playedAnimations = {}

        local npcBody = {
            x = 1,
            y = 0,
            z = 0,
            getX = function(self) return self.x end,
            getY = function(self) return self.y end,
            getZ = function(self) return self.z end,
            isDead = function() return false end,
            isProne = function() return false end,
            isCrawling = function() return false end,
            setZombiesDontAttack = function(_, value)
                zombiesDontAttack = value
            end,
        }

        local zombie = {
            x = 0,
            y = 0,
            z = 0,
            getX = function(self) return self.x end,
            getY = function(self) return self.y end,
            getZ = function(self) return self.z end,
            isDead = function() return false end,
            getOnlineID = function() return 44 end,
            getActionStateName = function() return "idle" end,
            getBumpType = function() return bumpType end,
            setBumpType = function(_, value) bumpType = value end,
            setBumpedChr = function() end,
            setBumpDone = function() end,
            setVariable = function() end,
        }

        local record = {
            id = "wall_npc",
            alive = true,
            presenceState = "live",
            runtime = {},
            health = { state = "normal" },
        }

        PNC = {
            Const = {
                PRESENCE_LIVE = "live",
                ZOMBIE_BITE_APPLY_DELAY_MS = 200,
                ZOMBIE_BITE_CLEAR_DELAY_MS = 500,
                ZOMBIE_BITE_DISTANCE = 1.2,
                BITE_RELEASE_TIMEOUT_MS = 650,
                ZOMBIE_ATTACK_DAMAGE = 10,
            },
            Core = {
                Now = function() return now end,
                Distance = function(x1, y1, x2, y2)
                    local dx = x2 - x1
                    local dy = y2 - y1
                    return math.sqrt((dx * dx) + (dy * dy))
                end,
                DistanceSq = function(x1, y1, x2, y2)
                    local dx = x2 - x1
                    local dy = y2 - y1
                    return (dx * dx) + (dy * dy)
                end,
                LogRecordDebug = function() end,
                Log = function() end,
            },
            Registry = {
                Get = function(id)
                    return id == record.id and record or nil
                end,
            },
            Health = {
                ApplyDamage = function()
                    damageCount = damageCount + 1
                    return true
                end,
            },
            Animation = {
                PlayBump = function(body, _, requestedBumpType)
                    if body == zombie then
                        playedAnimations[#playedAnimations + 1] = requestedBumpType
                    end
                    return true, "test"
                end,
            },
            Sandbox = {
                CanZombieTargetRecord = function() return true end,
            },
            Perception = {
                CanSeeWorldObject = function()
                    return visibilityKind == "clear"
                        or visibilityKind == "clearthroughopendoor",
                        visibilityKind
                end,
            },
            TraversalQuery = {
                CanStep = function()
                    return laneClear, laneReason
                end,
            },
            ZombieAggro = {
                State = { bites = {} },
                Internal = {
                    ensureZombieID = function() return "z44" end,
                    canZombieAttack = function() return true end,
                    rememberZombieAttacker = function() end,
                },
                Activate = function() end,
            },
        }

        getCell = function() return {} end

        T.load(FILE)

        T.truthy(
            PNC.ZombieAggro.TryStartBite(zombie, npcBody, record) == false,
            "wall-separated zombie started a bite"
        )
        T.truthy(bumpType == "", "blocked bite entered the bump graph")
        T.truthy(record.runtime.zombieAttackLane.reason == "bite_lane_wall",
            "blocked wall lane was not diagnosed")

        laneClear = true
        laneReason = "clear"
        visibilityKind = "clear"
        T.truthy(PNC.ZombieAggro.TryStartBite(zombie, npcBody, record) == true,
            "clear adjacent lane did not start a bite")
        T.equal(bumpType, "PNC_ZombieBiteStart",
            "bite must play wild zombie grab windup immediately on start")
        T.equal(zombiesDontAttack, true,
            "scripted bite reopened native targeting for the shell")

        laneClear = false
        laneReason = "wall"
        visibilityKind = "blocked"
        now = 1100
        T.truthy(PNC.ZombieAggro.UpdateBiteState(zombie, now) == true,
            "blocked in-flight bite was not handled")
        T.truthy(damageCount == 0,
            "bite applied damage after a wall closed the attack lane")
        T.truthy(PNC.ZombieAggro.State.bites.z44.phase == "release",
            "blocked in-flight bite did not enter release")
        T.truthy(PNC.ZombieAggro.State.bites.z44.releaseReason == "bite_lane_wall",
            "blocked in-flight bite lost its wall reason")

        now = 1250
        T.truthy(PNC.ZombieAggro.UpdateBiteState(zombie, now) == true,
            "blocked bite release was not finalized")

        laneClear = true
        laneReason = "clear"
        visibilityKind = "clear"
        T.truthy(PNC.ZombieAggro.TryStartBite(zombie, npcBody, record) == true,
            "second clear bite did not start")
        now = 1500
        T.truthy(PNC.ZombieAggro.UpdateBiteState(zombie, now) == true,
            "successful bite impact was not resolved")
        T.equal(damageCount, 1, "successful bite did not apply damage")
        T.equal(bumpType, "PNC_Bite",
            "successful bite must set wild zombie PNC_Bite bump directly")
        T.equal(#playedAnimations, 0,
            "wild zombie must not route through NPC Animation.PlayBump")
        T.equal(PNC.ZombieAggro.BiteInternal.ResolveVisualBumpType(
            "scratch", "Bite"
        ), "PNC_Bite", "scratch must use authentic zombie attack clip")
        T.equal(PNC.ZombieAggro.BiteInternal.ResolveVisualBumpType(
            "laceration", "Bite"
        ), "PNC_Bite", "laceration must use authentic zombie attack clip")
        T.equal(PNC.ZombieAggro.BiteInternal.ResolveVisualBumpType(
            "bite", "BiteLow"
        ), "PNC_BiteLow", "low bite must use PNC_BiteLow")

        -- Impact holds through the 1000ms Zombie_Bite_Success clip before releasing.
        now = 2200
        T.truthy(
            PNC.ZombieAggro.UpdateBiteState(zombie, now) == true,
            "active impact bite should remain active during clip playback"
        )
        T.equal(PNC.ZombieAggro.State.bites.z44.phase, "impact",
            "impact bite should not release before the 1000ms clip window")

        now = 2550
        T.truthy(
            PNC.ZombieAggro.UpdateBiteState(zombie, now) == true,
            "successful bite release was not started after clip duration"
        )
        now = 2600
        T.truthy(
            PNC.ZombieAggro.UpdateBiteState(zombie, now) == true,
            "successful bite release did not complete before handoff test"
        )
        now = 2650
        T.truthy(
            PNC.ZombieAggro.TryStartBite(zombie, npcBody, record) == true,
            "pre-impact handoff test bite did not start"
        )
        T.equal(PNC.ZombieAggro.State.bites.z44.phase, "windup",
            "pre-impact handoff test did not leave a windup bite entry")
        now = 2700
        T.truthy(
            PNC.ZombieAggro.BiteInternal.CancelBeforeImpact(
                "z44", "native_player_handoff", now
            ),
            "native-player handoff did not cancel pre-impact windup"
        )
        T.equal(damageCount, 1,
            "pre-impact native-player handoff incorrectly applied bite damage")
        T.equal(PNC.ZombieAggro.State.bites.z44, nil,
            "pre-impact handoff left a stale bite entry")
    end)

    T.test("zombie_damage_model", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "PsychopatzCore", "common" },
        })

        local now = 1000
        local staminaRatio = 1
        local fitness = 0
        local nearby = 1
        local randomValues = {}

        ZombRand = function()
            return table.remove(randomValues, 1) or 0
        end

        PNC = {
            Const = {
                NPC_ZOMBIE_DEFENSE_RADIUS = 2.2,
                NPC_ZOMBIE_DEFENSE_REFRESH_MS = 200,
                NPC_ZOMBIE_DEFENSE_PUSH_CHANCE = 0.5,
            },
            Core = {
                Now = function() return now end,
                Clamp = function(value, minimum, maximum)
                    return math.max(minimum, math.min(maximum, value))
                end,
                DistanceSq = function(x1, y1, x2, y2)
                    local dx = x2 - x1
                    local dy = y2 - y1
                    return dx * dx + dy * dy
                end,
                IsManagedNPCBody = function() return false end,
                DeepCopy = function(value)
                    if type(value) ~= "table" then return value end
                    local copy = {}
                    for key, item in pairs(value) do
                        copy[key] = PNC.Core.DeepCopy(item)
                    end
                    return copy
                end,
            },
            Skills = {
                GetLevel = function(_, skill)
                    T.equal(skill, "Fitness", "damage model skill")
                    return fitness
                end,
            },
            Stamina = {
                GetRatio = function() return staminaRatio end,
            },
            SpatialIndex = {
                QueryZombies = function()
                    local output = {}
                    for index = 1, nearby do
                        output[index] = {
                            isDead = function() return false end,
                            getX = function() return index * 0.2 end,
                            getY = function() return 0 end,
                            getZ = function() return 0 end,
                        }
                    end
                    return output
                end,
            },
            Perception = {
                GetZombieCandidatesAt = function(x, y, z, radius)
                    return PNC.SpatialIndex.QueryZombies(x, y, radius)
                end,
            },
            Sandbox = {
                NPCZombieDamageModelEnabled = function() return true end,
                NPCZombieDamageStaminaStartRatio = function() return 0.30 end,
                NPCZombieDamageBaseChance = function() return 0 end,
                NPCZombieDamageHitRadius = function() return 2.2 end,
                NPCZombieDamageCrowdChancePerExtra = function() return 5 end,
                NPCZombieDamageCrowdEscalation = function() return 2 end,
                NPCZombieDamageCrowdChanceCap = function() return 100 end,
                NPCZombieDamageMinimumSkillMitigation = function() return 15 end,
                NPCZombieDamageFitnessMitigationScale = function() return 45 end,
                NPCZombieDamageMaximumSkillMitigation = function() return 60 end,
            },
            NPCWounds = {
                ChooseZombieAttackPart = function()
                    return { id = "Torso_Upper" }
                end,
                RollZombieAttackType = function()
                    error("wound type must not roll while stamina is safe")
                end,
            },
        }

        local Defense = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Combat/PNC_Combat_Defense.lua"
        )

        local record = {
            id = "damage_model",
            x = 0,
            y = 0,
            z = 0,
            runtime = {},
        }
        local body = {
            getX = function() return 0 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
        }

        local chance, details = Defense.CalculateDamageChance(record, 1)
        T.near(chance, 0, 0.000001, "full stamina is immune")
        T.near(details.crowdChance, 0, 0.000001, "one zombie crowd chance")

        randomValues = { 0, 0 }
        local avoided, safeResult = Defense.ResolveZombieAttack(
            record,
            body,
            {},
            now
        )
        T.equal(avoided, true, "safe stamina avoids the attack")
        T.equal(safeResult.outcome, "stamina_safe", "safe stamina outcome")

        staminaRatio = 0
        nearby = 2
        chance, details = Defense.CalculateDamageChance(record, nearby)
        T.near(details.crowdChance, 5, 0.000001, "two zombie crowd chance")
        T.near(chance, 0.0425, 0.000001, "two zombie exhausted chance")

        PNC.NPCWounds.RollZombieAttackType = function() return "bite" end
        randomValues = { 0 }
        local exposed, exposedResult = Defense.ResolveZombieAttack(
            record,
            body,
            {},
            now + 201
        )
        T.equal(exposed, false, "low stamina exposes the attack")
        T.equal(exposedResult.damageType, "bite", "bite type rolls after exposure")

        nearby = 3
        chance, details = Defense.CalculateDamageChance(record, nearby)
        T.near(details.crowdChance, 10, 0.000001, "three zombie crowd chance")
        T.near(chance, 0.085, 0.000001, "three zombie exhausted chance")

        fitness = 10
        chance = Defense.CalculateDamageChance(record, 3)
        T.near(chance, 0.04, 0.000001, "Fitness mitigates crowd chance")

        SandboxVars = {
            ProjectHoomans = {
                NPCZombieDamageModel = true,
                NPCZombieClothingConditionExponent = 1,
                NPCZombieClothingBlockMultiplier = 1,
                NPCZombieClothingSafeDurabilityLoss = 1,
                NPCZombieClothingPenetratingDurabilityLoss = 2,
                NPCZombieClothingDowngradeLaceration = 25,
                NPCZombieClothingDowngradeScratch = 60,
                NPCZombieBiteChance = 20,
                NPCZombieLacerationChance = 30,
            },
        }

        PNC = PNC
        PNC.Sandbox = nil
        T.load("ProjectHoomans", "shared", "PNC/Core/Base/PNC_Sandbox.lua")
        local Wounds = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Health/PNC_NPCWounds.lua"
        )

        local condition = 10
        local coveredParts = {
            size = function() return 1 end,
            get = function(_, index)
                return index == 0 and "Torso_Upper" or nil
            end,
        }
        local item = {
            getCoveredParts = function() return coveredParts end,
            getBiteDefense = function() return 80 end,
            getScratchDefense = function() return 60 end,
            getCondition = function() return condition end,
            getConditionMax = function() return 10 end,
            setCondition = function(_, value) condition = value end,
        }
        local wornEntry = {
            getItem = function() return item end,
            getLocation = function() return "FullSuit" end,
        }
        local wornItems = {
            size = function() return 1 end,
            get = function() return wornEntry end,
        }
        local clothingBody = {
            getWornItems = function() return wornItems end,
        }
        local part = { id = "Torso_Upper" }

        randomValues = { 0 }
        local clothing = Wounds.ResolveZombieClothing(
            clothingBody,
            part,
            "bite"
        )
        T.equal(clothing.blocked, true, "clothing blocks the bite")
        T.equal(clothing.finalWoundType, nil, "blocked bite has no wound")
        T.equal(condition, 9, "blocked clothing loses one condition")

        condition = 10
        randomValues = { 9999 }
        clothing = Wounds.ResolveZombieClothing(
            clothingBody,
            part,
            "bite"
        )
        T.equal(clothing.blocked, false, "penetrating clothing roll")
        T.equal(clothing.finalWoundType, "scratch", "strong clothing downgrades bite")
        T.equal(condition, 8, "penetrating clothing loses two condition")

        randomValues = { 0 }
        T.equal(Wounds.RollZombieAttackType(), "bite", "bite type roll remains independent")

        local attackRecord = {
            id = "zombie_authority",
            x = 0,
            y = 0,
            z = 0,
            alive = true,
            presenceState = "live",
            runtime = {},
            health = {
                current = 100,
                max = 100,
                state = "normal",
                body = { parts = {}, wounds = {} },
            },
        }
        local attackBody = {}
        local allowed, attackResult = Wounds.ResolveZombieAttack(
            attackRecord, attackBody, nil, "zombie_1"
        )
        T.equal(allowed, false, "legacy attack fails closed without authority service")
        T.equal(attackResult.outcome, "not_authority",
            "legacy attack reports missing authority")
        allowed, attackResult = Wounds.ApplyResolvedZombieAttack(
            attackRecord,
            attackBody,
            nil,
            "zombie_1",
            { part = Wounds.Parts.Torso_Upper, damageType = "scratch" }
        )
        T.equal(allowed, false, "resolved attack fails closed without authority service")
        T.equal(attackResult.outcome, "not_authority",
            "resolved attack reports missing authority")

        PNC.Core.IsAuthority = function() return false end
        allowed, attackResult = Wounds.ResolveZombieAttack(
            attackRecord, attackBody, nil, "zombie_1"
        )
        T.equal(allowed, false, "client cannot apply legacy zombie damage")
        T.equal(attackResult.outcome, "not_authority",
            "legacy client rejection outcome")
        allowed, attackResult = Wounds.ApplyResolvedZombieAttack(
            attackRecord,
            attackBody,
            nil,
            "zombie_1",
            { part = Wounds.Parts.Torso_Upper, damageType = "scratch" }
        )
        T.equal(allowed, false, "client cannot apply resolved zombie damage")
        T.equal(attackResult.outcome, "not_authority",
            "resolved client rejection outcome")
        T.equal(attackRecord.health.current, 100,
            "authority rejections leave health unchanged")
        T.equal(next(attackRecord.health.body.wounds), nil,
            "authority rejections leave wound state unchanged")

        PNC.Core.IsAuthority = function() return true end
        PNC.Sandbox.NPCZombieWoundChance = function() return 100 end
        PNC.Sandbox.NPCZombieBiteChance = function() return 0 end
        PNC.Sandbox.NPCZombieLacerationChance = function() return 0 end
        PNC.Health = {
            Ensure = function(record) return record.health end,
            ApplyDamage = function(record, _, event)
                record.health.current = record.health.current - event.amount
                return true
            end,
        }
        local zombieDebugMessages = {}
        PNC.Core.IsRecordDebugEnabled = function(record)
            return record and record.runtime and record.runtime.debug == true
        end
        PNC.Core.LogRecordDebug = function(_, message)
            zombieDebugMessages[#zombieDebugMessages + 1] = message
        end

        local function makeAttackVictim(id)
            return {
                id = id,
                x = 0,
                y = 0,
                z = 0,
                alive = true,
                presenceState = "live",
                runtime = {},
                health = {
                    current = 100,
                    max = 100,
                    state = "normal",
                    body = { parts = {}, wounds = {} },
                },
            }
        end

        local legacyVictim = makeAttackVictim("legacy_attack")
        legacyVictim.runtime.debug = true
        randomValues = { 0, 9999, 0 }
        allowed, attackResult = Wounds.ResolveZombieAttack(
            legacyVictim, attackBody, nil, "zombie_2"
        )
        T.equal(allowed, true, "authoritative legacy attack applies damage")
        T.equal(attackResult.outcome, "wounded", "legacy attack outcome")
        T.truthy(legacyVictim.health.body.wounds[attackResult.partId],
            "legacy attack records its body-part wound")
        T.contains(zombieDebugMessages[#zombieDebugMessages],
            "health.zombie_attack route=direct")
        T.contains(zombieDebugMessages[#zombieDebugMessages],
            "status=applied reason=wounded")
        T.contains(zombieDebugMessages[#zombieDebugMessages],
            "attacker=zombie_2")
        PNC.NPCWounds.Internal.LogZombieAttackDebug(
            legacyVictim,
            "legacy\n" .. string.rep("r", 100),
            "rejected",
            "bad\nreason",
            { unsafe = true },
            "Torso_Upper",
            "scratch",
            { unsafe = true }
        )
        local boundedMessage = zombieDebugMessages[#zombieDebugMessages]
        T.contains(boundedMessage, "attacker=unsupported")
        T.contains(boundedMessage, "damage=unsupported")
        T.truthy(not string.find(boundedMessage, "\n", 1, true),
            "diagnostics strip control characters")
        T.truthy(#boundedMessage < 500, "diagnostic fields are length bounded")

        local resolvedVictim = makeAttackVictim("resolved_attack")
        allowed, attackResult = Wounds.ApplyResolvedZombieAttack(
            resolvedVictim,
            attackBody,
            nil,
            "zombie_3",
            {
                part = Wounds.Parts.Torso_Upper,
                damageType = "scratch",
                damageModel = false,
                damageChance = 100,
                damageRoll = 0,
            }
        )
        T.equal(allowed, true, "authoritative resolved attack applies damage")
        T.equal(attackResult.outcome, "wounded", "resolved attack outcome")
        T.equal(attackResult.partId, "Torso_Upper",
            "resolved attack preserves its selected body part")
        T.truthy(resolvedVictim.health.body.wounds.Torso_Upper,
            "resolved attack records its body-part wound")

        local rejectedVictim = makeAttackVictim("rejected_attack")
        PNC.Health.ApplyDamage = function() return false end
        allowed, attackResult = Wounds.ApplyResolvedZombieAttack(
            rejectedVictim,
            attackBody,
            nil,
            "zombie_4",
            {
                part = Wounds.Parts.Torso_Upper,
                damageType = "scratch",
                damageModel = false,
            }
        )
        T.equal(allowed, false, "rejected health damage rejects the wound")
        T.equal(attackResult.outcome, "damage_rejected",
            "resolved damage rejection is reported")
        T.equal(rejectedVictim.health.body.wounds.Torso_Upper, nil,
            "rejected health damage rolls back the wound")

        local unavailableVictim = makeAttackVictim("unavailable_attack")
        PNC.Health = nil
        allowed, attackResult = Wounds.ApplyResolvedZombieAttack(
            unavailableVictim,
            attackBody,
            nil,
            "zombie_5",
            {
                part = Wounds.Parts.Torso_Upper,
                damageType = "scratch",
                damageModel = false,
            }
        )
        T.equal(allowed, false, "missing Health API safely rejects the attack")
        T.equal(attackResult.outcome, "damage_unavailable",
            "missing Health API has an explicit result")
        T.equal(unavailableVictim.health.body.wounds.Torso_Upper, nil,
            "missing Health API leaves wound state unchanged")
    end)

    T.test("zombie_grapple_struggle", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local now = 1000
        local playedBumps = {}
        local staggerCalls = 0

        PNC = {
            Const = {
                ZOMBIE_BITE_APPLY_DELAY_MS = 450,
            },
            Core = {
                Now = function() return now end,
            },
            Animation = {
                PlayBump = function(body, record, bumpType, opts)
                    playedBumps[#playedBumps + 1] = {
                        body = body,
                        bumpType = bumpType,
                        opts = opts,
                    }
                    return true
                end,
            },
            CombatUnarmed = {
                ApplyZombieShove = function(attacker, zombie, opts)
                    staggerCalls = staggerCalls + 1
                    return true
                end,
            },
            ZombieAggro = {
                State = { bites = {} },
                BiteInternal = {},
            },
        }

        SandboxVars = { ZombieLore = { ZombiesDragDown = true } }

        T.load("ProjectHoomans", "shared", "PNC/Core/Zombies/PNC_ZombieAggro_Bite/PNC_ZombieAggro_Bite_Grapple.lua")
        local BiteInternal = PNC.ZombieAggro.BiteInternal
        local State = PNC.ZombieAggro.State

        local function makeBody(side, item)
            local faced, onFloor = 0, false
            return {
                getFaced = function() return faced end,
                isOnFloor = function() return onFloor end,
                faceThisObject = function() faced = faced + 1 end,
                setOnFloor = function(_, v) onFloor = v == true end,
                testDotSide = function() return side or "front" end,
                getPrimaryHandItem = function() return item end,
            }
        end

        local zombie1 = makeBody()
        local npcBody = makeBody("front", {
            isRanged = function() return false end,
            isTwoHandWeapon = function() return true end,
        })
        local record = { id = "npc_grapple_1", runtime = {} }
        local entry1 = { zombieId = "z1", npcId = "npc_grapple_1", bumpType = "Bite", phase = "windup" }
        State.bites.z1 = entry1

        -- 1. Front grab resolves valid PNC_NPCBiteDefended + movement hold + mutual facing
        local struggleBump = BiteInternal.BeginGrapple(entry1, record, zombie1, npcBody, now)
        T.equal(struggleBump, "PNC_NPCBiteDefended", "front grab uses PNC_NPCBiteDefended")
        T.truthy(record.runtime.grappleHoldUntil > now, "grapple sets bounded movement hold")
        T.equal(zombie1.getFaced(), 1, "zombie faces NPC")
        T.equal(npcBody.getFaced(), 1, "NPC faces zombie")

        -- 2. Defended shove-off resolves unified PNC_Shove, staggers zombie via real ApplyZombieShove, frees hold
        entry1.pushed = true
        local phase, outBump = BiteInternal.ResolveGrappleOutcome(
            entry1, record, zombie1, npcBody, false, true, now + 450
        )
        T.equal(phase, "defended", "defended outcome phase")
        T.equal(outBump, "PNC_Shove", "shove-off uses unified PNC_Shove BumpType")
        T.equal(staggerCalls, 1, "zombie receives break-free staggerback via real CombatUnarmed.ApplyZombieShove")
        T.equal(record.runtime.grappleHoldUntil, nil, "break-free clears movement hold")

        -- 3. Rear grab uses valid PNC_NPCBiteReactBehind
        local rearNpc = makeBody("behind", nil)
        T.equal(
            BiteInternal.ResolveNPCStruggleBump(zombie1, rearNpc),
            "PNC_NPCBiteReactBehind",
            "rear grab uses PNC_NPCBiteReactBehind"
        )

        -- 4. Multi-zombie drag-down (>= 3 simultaneous grapplers -> OnFloor + BiteLow)
        local entry2 = { zombieId = "z2", npcId = "npc_grapple_1", bumpType = "Bite", phase = "windup" }
        local entry3 = { zombieId = "z3", npcId = "npc_grapple_1", bumpType = "Bite", phase = "windup" }
        State.bites.z2 = entry2
        State.bites.z3 = entry3
        BiteInternal.BeginGrapple(entry3, record, zombie1, npcBody, now + 100)
        T.truthy(entry3.dragDown, "3 simultaneous grapplers trigger drag-down")
        T.equal(entry3.bumpType, "BiteLow", "drag-down switches bite bump to BiteLow")
        T.truthy(npcBody.isOnFloor(), "drag-down knocks NPC to floor")

        -- 5. Heroic interrupt clears grapple hold once last grappler releases
        State.bites.z1 = nil
        State.bites.z2 = nil
        BiteInternal.ReleaseGrappleHold(record, entry2)
        T.truthy(record.runtime.grappleHoldUntil ~= nil, "hold stays while z3 still grappling")
        State.bites.z3 = nil
        BiteInternal.ReleaseGrappleHold(record, entry3)
        T.equal(record.runtime.grappleHoldUntil, nil, "hold clears immediately once all grapplers release")
    end)

    T.test("zombie_observation_evidence", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
        })

        PNC = {
            ConvoEngine = {},
            Relationships = {},
            Conduct = {},
        }
        local Providers = T.load(
            "ProjectHoomans", "shared",
            "PNC/ConvoEngine/Interaction/Providers.lua"
        )

        local context = {
            npcID = "npc1",
            zombiePressure = "horde",
            zombieObservation = {
                nearbyCount = 10,
                hordeCount = 8,
                band = "horde",
                tacticalHorde = true,
            },
            semanticDialogueContext = {
                recentTurns = {},
            },
            worldContext = {
                worldAgeHours = 5,
            },
        }
        local projected = Providers.ProjectDialogue(context)
        T.equal(projected.world.zombiePressure, "horde", "world pressure band")
        T.equal(projected.world.nearbyZombieCount, 10, "world nearby count")
        T.equal(projected.world.hordeZombieCount, 8, "world horde count")
        T.truthy(projected.world.tacticalHorde, "world tactical horde")
        T.truthy(projected.world.immediateDanger, "horde marks immediate danger")

        local found
        for _, row in ipairs(projected.evidence.rows or {}) do
            if row.providerID == "projecthoomans.zombie_observation" then
                found = row
                break
            end
        end
        T.truthy(found, "current zombie pressure is semantic evidence")
        T.equal(found.sourceTier, "SESSION", "current pressure stays runtime/session")
        T.equal(found.eventType, "zombie_pressure_current", "current event type")
        T.equal(found.retentionSalience, 0, "current pressure is not retention weight")
    end)

    T.test("zombie_pool_reuse_regression", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "shared" } })

        local BODY_ROOT = T.path(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Presence/PNC_BodyLifecycle/"
        )

        local function makeToken(npcId)
            local data = {
                PNC_LiveShellToken = true,
                PNC_LiveShellTokenVersion = 1,
                PNC_LiveShellTokenNPCId = npcId,
                PNC_LiveShellLifecycleOnly = true,
            }
            return {
                getFullType = function() return "Base.IDcard" end,
                getModData = function() return data end,
            }
        end

        local function makeLooseItem(fullType)
            local data = {}
            return {
                getFullType = function() return fullType or "Base.Apple" end,
                getModData = function() return data end,
            }
        end

        local function makeZombie(opts)
            opts = opts or {}
            local items = {}
            local itemList = {
                size = function() return #items end,
                get = function(_, idx) return items[idx + 1] end,
            }
            local container = {
                getItems = function() return itemList end,
                AddItem = function(_, item)
                    items[#items + 1] = item
                    return item
                end,
                Remove = function(_, item)
                    for i = #items, 1, -1 do
                        if items[i] == item then
                            table.remove(items, i)
                            return true
                        end
                    end
                    return false
                end,
                removeAllItems = function()
                    items = {}
                end,
            }
            local vars = {
                PNCActor = opts.pncActor == true,
                PNCLive = opts.pncLive == true,
            }
            local modData = opts.modData or {
                PNC_UUID = opts.npcId or "npc_pool_1",
                PNC_NPC = true,
                PNC_BodyLease = "lease_1",
                PNC_BodyKind = "live",
                PNC_Owner = "ProjectHoomans",
                unrelatedKey = "keep_non_pnc",
            }
            local z
            z = {
                current = opts.square or { x = 10, y = 20, z = 0 },
                outfitID = opts.outfitID or 6554006,
                useless = opts.useless == true,
                noTeeth = opts.noTeeth == true,
                blockRemoval = opts.blockRemoval == true,
                _items = function() return items end,
                getInventory = function() return container end,
                getModData = function() return modData end,
                getCurrentSquare = function(self) return self.current end,
                getPersistentOutfitID = function(self) return self.outfitID end,
                getX = function() return 10 end,
                getY = function() return 20 end,
                getZ = function() return 0 end,
                isDead = function() return false end,
                isUseless = function(self) return self.useless end,
                setUseless = function(self, value) self.useless = value == true end,
                setNoTeeth = function(self, value) self.noTeeth = value == true end,
                setRunning = function() end,
                setReanimate = function() end,
                setTarget = function() end,
                setAttackedBy = function() end,
                clearAggroList = function() end,
                getVariableBoolean = function(_, key) return vars[key] == true end,
                clearVariable = function(_, key) vars[key] = nil end,
                setVariable = function(_, key, val) vars[key] = val end,
                removeFromWorld = function(self)
                    self.removedFromWorld = true
                end,
                removeFromSquare = function(self)
                    self.removedFromSquare = true
                    if not self.blockRemoval then
                        self.current = nil
                    end
                end,
            }
            if opts.withToken ~= false then
                container:AddItem(makeToken(opts.npcId or "npc_pool_1"))
            end
            if opts.withLoose ~= false then
                container:AddItem(makeLooseItem("Base.Apple"))
            end
            return z
        end

        Events = {
            OnZombieCreate = { Add = function() end, Remove = function() end },
            OnZombieUpdate = { Add = function() end, Remove = function() end },
        }

        IsoWorld = {
            getZombiesDisabled = function() return false end,
        }

        getGameTime = function()
            return {
                getWorldAgeHours = function() return 100 end,
            }
        end

        local registry = {
            Data = {
                npc_pool_1 = {
                    id = "npc_pool_1",
                    name = "Pool Victim",
                    alive = true,
                    presenceState = "abstract",
                    x = 10,
                    y = 20,
                    z = 0,
                    runtime = {},
                },
            },
            LiveByID = {},
        }
        registry.Get = function(id) return registry.Data[tostring(id)] end
        registry.ForEach = function(fn)
            for _, rec in pairs(registry.Data) do
                fn(rec)
            end
        end
        registry.GetLiveZombie = function(id) return registry.LiveByID[tostring(id)] end

        PNC = {
            Core = {
                Now = function() return 1000 end,
                IsAuthority = function() return true end,
                IsManagedNPCBody = function() return false end,
                LogWarn = function() end,
                LogInfo = function() end,
                LogDebug = function() end,
            },
            Const = {
                PRESENCE_LIVE = "live",
                PRESENCE_ABSTRACT = "abstract",
                PRESENCE_CORPSE = "corpse",
                HUSK_LEDGER_MATCH_RADIUS = 2.0,
                HUSK_REAP_MAX_ATTEMPTS = 2,
                HUSK_REAP_PUMP_INTERVAL_MS = 250,
                HUSK_REAP_SWEEP_INTERVAL_MS = 1000,
                HUSK_REAP_PENDING_MAX = 8,
            },
            BodyLifecycle = {
                Internal = {
                    registry = function() return registry end,
                },
                IsShellCarrierID = function(id) return tonumber(id) == 6554006 end,
            },
            WorldCensus = {
                GetAll = function() return {} end,
            },
        }

        T.load(BODY_ROOT .. "PNC_BodyLifecycle_LiveShellToken.lua")
        T.load(BODY_ROOT .. "PNC_BodyLifecycle_World.lua")
        T.load(BODY_ROOT .. "PNC_BodyLifecycle_HuskReaper.lua")
        T.load(BODY_ROOT .. "PNC_BodyLifecycle_Startup/PNC_BodyLifecycle_Startup_Identity.lua")

        local Lifecycle = PNC.BodyLifecycle
        local Internal = Lifecycle.Internal

        -- Scenario 1: Internal.removeZombie sanitizes detached zombie before pool reuse.
        local z1 = makeZombie({
            npcId = "npc_pool_1",
            pncActor = true,
            pncLive = true,
            useless = true,
            noTeeth = true,
            outfitID = 6554006,
        })
        T.equal(Lifecycle.GetLiveShellTokenNPCId(z1), "npc_pool_1", "token seeded")
        T.truthy(Internal.removeZombie(z1), "removeZombie should detach z1")
        T.equal(Lifecycle.GetLiveShellTokenNPCId(z1), nil,
            "detached zombie must not retain PNC_LiveShellToken")
        T.equal(#z1._items(), 0, "detached zombie inventory must be cleared")
        T.equal(z1:getModData().PNC_UUID, nil, "PNC_UUID must be cleared on detach")
        T.equal(z1:getModData().PNC_BodyLease, nil, "PNC_BodyLease must be cleared on detach")
        T.equal(z1:getModData().unrelatedKey, "keep_non_pnc",
            "non-PNC modData keys should not be broken")
        T.equal(z1:getVariableBoolean("PNCActor"), false, "PNCActor cleared on detach")
        T.equal(z1:getVariableBoolean("PNCLive"), false, "PNCLive cleared on detach")
        T.equal(z1:isUseless(), false, "useless reset to false so pooled vanilla zombie can attack")
        T.equal(z1.noTeeth, false, "noTeeth reset to false")

        -- Re-attach that recycled instance as a freshly spawned vanilla zombie (No Outfit).
        z1.current = { x = 50, y = 60, z = 0 }
        z1.outfitID = 4456633
        local foundId1, strong1, weak1 = Internal.GetLiveShellIdentity(z1)
        T.equal(foundId1, nil, "recycled vanilla zombie must not resolve an NPC id")
        T.equal(strong1, false, "recycled vanilla zombie must not have strong shell identity")
        T.equal(weak1, false, "recycled vanilla zombie must not have weak useless flag")

        -- Scenario 2: Failed removal keeps zombie harmless and retains token for retry.
        local zBlocked = makeZombie({
            npcId = "npc_pool_1",
            pncActor = true,
            useless = false,
            blockRemoval = true,
        })
        T.falsy(Internal.removeZombie(zBlocked),
            "blocked removal must report false when square remains non-nil")
        T.equal(zBlocked:isUseless(), true,
            "failed removal must keep attached shell useless/harmless")
        T.equal(Lifecycle.GetLiveShellTokenNPCId(zBlocked), "npc_pool_1",
            "failed removal must retain token so retry sweep can clean it")

        -- Scenario 3: Engine-virtualized pool zombie popped directly via OnZombieCreate
        -- (simulating PZ calling resetForReuse which wiped modData but kept inventory + useless=true).
        local zEngine = makeZombie({
            npcId = "npc_pool_1",
            outfitID = 4390983,
            useless = true,
            noTeeth = true,
            modData = {},
        })
        Lifecycle.HuskReaper.pending = {}
        Lifecycle.OnZombieCreate(zEngine)
        T.equal(Lifecycle.GetLiveShellTokenNPCId(zEngine), nil,
            "OnZombieCreate must strip stale live-shell tokens from pooled zombies")
        T.equal(#zEngine._items(), 0,
            "OnZombieCreate must clear leftover pooled inventory when stale token was found")
        T.equal(zEngine:isUseless(), false,
            "OnZombieCreate must restore useless=false on recycled pooled vanilla zombie")
        T.equal(#Lifecycle.HuskReaper.pending, 0,
            "OnZombieCreate must not queue scrubbed vanilla zombie into HuskReaper")
        local foundId3, strong3, weak3 = Internal.GetLiveShellIdentity(zEngine)
        T.equal(foundId3, nil, "engine-recycled vanilla zombie has no NPC id")
        T.equal(strong3, false, "engine-recycled vanilla zombie has no strong shell identity")
        T.equal(weak3, false, "engine-recycled vanilla zombie is not marked useless")

        -- Scenario 4: OnHuskZombieUpdate fallback call must NOT strip tokens from
        -- chunk-loaded shells that legitimately need startup rehydration/identity.
        local zChunk = makeZombie({
            npcId = "npc_pool_1",
            outfitID = 4390983,
            useless = false,
            modData = {},
        })
        Lifecycle.OnZombieCreate(zChunk, "husk_zombie_update")
        T.equal(Lifecycle.GetLiveShellTokenNPCId(zChunk), "npc_pool_1",
            "husk_zombie_update source must preserve token on chunk-loaded shells")
    end)

    T.test("zombie_pursuit_compatibility", function()
        -- uses shared kernel T
        local now = 1000
        PNC = {
            Core = {
                Now = function() return now end,
                IsManagedNPCBody = function(body)
                    return body and body.hoomans == true
                end,
            },
            Const = {
                ZOMBIE_NPC_AGGRO_LEASE_MS = 8000,
                ZOMBIE_NPC_COMMIT_RADIUS = 14.0,
            },
            Registry = {},
            Stealth = {},
            Sandbox = {},
            Compatibility = {
                ActorOwnership = {
                    GetForeignOwner = function(body)
                        return body and body.foreignOwner or nil
                    end,
                },
            },
        }

        local zombie = {
            modData = {},
            target = nil,
            attackedBy = nil,
            getModData = function(self) return self.modData end,
            getTarget = function(self) return self.target end,
            getAttackedBy = function(self) return self.attackedBy end,
            getActionStateName = function() return "idle" end,
            setTarget = function(self, value) self.target = value end,
            setVariable = function(self, key, value)
                self.variables = self.variables or {}
                self.variables[key] = value
            end,
        }

        local player = {}
        instanceof = function(value, className)
            return className == "IsoPlayer" and value == player
        end

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Zombies/PNC_ZombieAggro_State.lua"
        )

        local pursuit = PNC.ZombieAggro.Pursuit
        local targeting = PNC.ZombieAggro.Internal
        local acquired, revision

        T.truthy(
            targeting.shouldPreferNPCOverPlayer(14 * 14, 2 * 2),
            "an eligible NPC inside the bounded commit radius should beat a closer player"
        )
        T.falsy(
            targeting.shouldPreferNPCOverPlayer(15 * 15, 2 * 2),
            "an NPC outside the bounded commit radius should not silently override the player"
        )

        acquired, revision = pursuit.TryAcquire(
            zombie, "ProjectHoomans", "Hoomans", "npc-1", now, 8000,
            100, "hoomans_npc"
        )
        T.truthy(acquired, "Hoomans should acquire an empty lease")
        T.equal(revision, 1, "first lease revision")
        T.equal(pursuit.GetLease(zombie, now).priority, 100,
            "Hoomans priority should be recorded")
        T.truthy(
            pursuit.CanWriteNative(zombie, "ProjectHoomans", now, 100),
            "the active Hoomans owner may write its native control lane"
        )

        zombie.target = player
        T.truthy(
            pursuit.CanWriteNative(zombie, "ProjectHoomans", now, 100),
            "an idle player target must not block NPC pursuit"
        )
        T.falsy(
            targeting.ShouldYieldToNativePlayerAttack(zombie, now),
            "an idle player target must not claim the vanilla combat lane"
        )
        zombie.actionState = "attack"
        zombie.getActionStateName = function(self) return self.actionState or "idle" end
        T.falsy(
            pursuit.CanWriteNative(zombie, "ProjectHoomans", now, 100),
            "Hoomans must yield once vanilla enters its player attack state"
        )
        T.truthy(
            targeting.ShouldYieldToNativePlayerAttack(zombie, now),
            "an active native player attack should claim the vanilla combat lane"
        )
        zombie.actionState = "lunge-network"
        T.truthy(
            targeting.ShouldYieldToNativePlayerAttack(zombie, now),
            "a network lunge should claim the vanilla combat lane"
        )
        T.truthy(
            targeting.BeginNativePlayerHandoff(
                zombie, player, now, "test_player_handoff"
            ),
            "native player handoff should complete"
        )
        T.equal(zombie.target, player,
            "native player handoff must preserve the player target")
        T.equal(zombie.variables.NoLungeAttack, false,
            "native player handoff must restore vanilla lunge control")
        T.falsy(
            pursuit.GetLease(zombie, now),
            "native player handoff must release the Hoomans pursuit lease"
        )
        zombie.target = nil
        zombie.actionState = "idle"
        targeting.ShouldYieldToNativePlayerAttack(zombie, now + 1)
        acquired = pursuit.TryAcquire(
            zombie, "ProjectHoomans", "Hoomans", "npc-1b", now, 8000,
            100, "hoomans_npc"
        )
        T.truthy(acquired,
            "Hoomans should reacquire its lease after the native player handoff")

        zombie.target = { foreignOwner = "Bandits" }
        T.equal(
            pursuit.GetNativeTargetOwner(zombie),
            "Bandits",
            "foreign native targets should identify their provider"
        )
        T.falsy(
            pursuit.CanWriteNative(zombie, "ProjectHoomans", now, 100),
            "Hoomans must not replace a foreign native target"
        )
        T.falsy(
            targeting.clearZombieTarget(zombie),
            "Hoomans must not clear a foreign native target"
        )
        T.equal(
            zombie.target.foreignOwner,
            "Bandits",
            "foreign native target must remain untouched"
        )
        zombie.target = nil
        zombie.attackedBy = { foreignOwner = "ProjectALifeNPCs" }
        T.equal(
            pursuit.GetNativeTargetOwner(zombie),
            "ProjectALifeNPCs",
            "foreign attackedBy state should also identify its provider"
        )
        T.falsy(
            pursuit.CanWriteNative(zombie, "ProjectHoomans", now, 100),
            "Hoomans must not clear a foreign attackedBy state"
        )
        zombie.attackedBy = nil

        acquired = pursuit.TryAcquire(
            zombie, "Bandits", "Bandits", "bandit-1", now, 8000,
            60, "bandit_npc"
        )
        T.falsy(acquired, "Bandits must yield to an active Hoomans lease")
        T.truthy(pursuit.ShouldYield(zombie, "Bandits", now, 60),
            "Bandits should observe the Hoomans lease")
        T.falsy(pursuit.ShouldYield(zombie, "ProjectHoomans", now, 100),
            "Hoomans should keep its higher-priority lease")

        now = 10001
        acquired, revision = pursuit.TryAcquire(
            zombie, "Bandits", "Bandits", "bandit-1", now, 8000,
            60, "bandit_npc"
        )
        T.truthy(acquired, "Bandits should acquire after lease expiry")
        T.equal(revision, 1, "replacement lease revision after expiry reset")
        T.equal(pursuit.GetLease(zombie, now).owner, "Bandits",
            "Bandits should own the replacement lease")

        acquired, revision = pursuit.TryAcquire(
            zombie, "ProjectHoomans", "Hoomans", "npc-2", now, 8000,
            100, "hoomans_npc"
        )
        T.truthy(acquired, "Hoomans should preempt a lower-priority Bandits lease")
        T.equal(revision, 2, "priority preemption revision")

        T.falsy(pursuit.Release(zombie, "Bandits"),
            "a foreign owner must not release the active lease")
        T.truthy(pursuit.Release(zombie, "ProjectHoomans"),
            "the active owner should release its lease")
        T.falsy(pursuit.GetLease(zombie, now), "released lease should be absent")

        acquired = pursuit.TryAcquire(
            zombie, "ProjectHoomans", "Hoomans", "npc-3", now, 8000,
            100, "hoomans_npc"
        )
        T.truthy(acquired, "Hoomans should reacquire after release")
        acquired = pursuit.TryAcquire(
            zombie, "Bandits", "Bandits", "bandit-2", now, 8000,
            110, "bandit_npc_bite"
        )
        T.truthy(acquired, "an active Bandits bite may finish before handoff")
        T.truthy(pursuit.ShouldYield(zombie, "ProjectHoomans", now, 100),
            "Hoomans should yield during the protected Bandits bite")
    end)
end)

return T.finish("combat_zombies.combat_zombies_delta")
