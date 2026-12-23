-- @allow-fault-injection: isolated unit seam stubs for Phases P1-P4 pathing hardening, symmetric surrender restraint, emergent horde pull & herd-thinning, squad heading cohesion, follower leash arc, and perf budget
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("combat.combat_herd_thinning_and_pathing", function()
    T.test("P1 pathing hardening: separate intent/native frame stamps, WalkTowardState owner clear, stable MoveIntent revision, detour grace", function()
        local now = 10000

        -- 1. MoveIntent revision ignores combatBlockReason debug-label churn.
        PNC = {
            Core = { Now = function() return now end },
        }
        T.load("ProjectHoomans", "shared", "PNC/Core/Behaviors/PNC_Behavior_MoveIntent.lua")
        local rec = { id = "npc_move", x = 0, y = 0, z = 0, activeJob = "AtCamp", activeBehavior = "CombatGuard:engaged", runtime = { combatBlockReason = "engaging_zombie" } }
        PNC.BehaviorMoveIntent.RequestMove(rec, 10, 5, 0, "walk", 0.6, "horde_pull_kite", { navigationPolicy = "combat", navigationProvider = "engine_path" })
        local rev1 = rec.runtime.moveIntent.revision
        rec.runtime.combatBlockReason = "horde_pull_kite"
        PNC.BehaviorMoveIntent.RequestMove(rec, 10, 5, 0, "walk", 0.6, "horde_pull_kite", { navigationPolicy = "combat", navigationProvider = "engine_path" })
        T.equal(rec.runtime.moveIntent.revision, rev1,
            "combatBlockReason debug-label change does not bump MoveIntent.revision")

        -- 2. EnsureNativeMovementOwner clears WalkTowardState when behavior2_move is active even before path2 publishes,
        --    while still returning false when called standalone with record == nil and path2 == nil.
        local stateName = "WalkTowardState"
        _G.ZombieIdleState = { instance = function() return "idle" end }
        local body = {
            getCurrentStateName = function() return stateName end,
            getPath2 = function() return nil end,
            changeState = function(_, nextState) stateName = nextState end,
        }
        PNC = {
            Core = { Now = function() return now end },
        }
        T.load("ProjectHoomans", "shared", "PNC/Core/Pathing/PNC_EnginePathPlanner_Context/PNC_EnginePathPlanner_Context_NativeState.lua")
        T.equal(PNC.EnginePathPlanner.Internal.EnsureNativeMovementOwner(body, "standalone", nil), false,
            "standalone call without record/path2 preserves WalkTowardState")
        T.equal(stateName, "WalkTowardState", "state unchanged without behavior2 ownership")

        local ownedRec = {
            id = "npc_gilberto",
            runtime = {
                localNavigation = { nativeActive = true, controllerMode = "behavior2_move" },
            },
        }
        T.equal(PNC.EnginePathPlanner.Internal.EnsureNativeMovementOwner(body, "after_behavior_path_request", ownedRec), true,
            "behavior2_move nativeActive clears stale WalkTowardState before path2 publishes")
        T.equal(stateName, "idle", "WalkTowardState transitioned to ZombieIdleState")

        -- 3. Separate scheduler intent frame stamp vs OnZombieUpdate native pump stamp.
        local behaviorUpdates = 0
        local nativeBody = {
            getX = function() return 0 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
            getCurrentStateName = function() return "idle" end,
            getActionStateName = function() return "idle" end,
            getPath2 = function() return {} end,
            getPathFindBehavior2 = function()
                return {
                    pathToLocation = function() end,
                    update = function() behaviorUpdates = behaviorUpdates + 1; return "Working" end,
                }
            end,
        }
        PNC = {
            Core = { Now = function() return now end },
            Const = { PRESENCE_LIVE = "live" },
            PathService = {
                CurrentFrame = function() return 42 end,
                Internal = {},
            },
            EnginePathPlanner = {
                Internal = {
                    IsMultiplayerAuthority = function() return false end,
                    RecoverStaleNativeBump = function() return false, nil end,
                    EnsureNativeMovementOwner = function() return false end,
                    GetPathBehavior = function(b) return b:getPathFindBehavior2() end,
                    IsAtRequestGoal = function() return false end,
                    HandoffUpcomingPassage = function() return false, nil end,
                    ResultMatches = function() return false end,
                    GetNativeTraversalState = function() return nil end,
                    SetServerMovementLease = function() end,
                    ClearEngineRequest = function() end,
                    HandleTraversalOwnership = function() return false, nil end,
                    UpdateRouteProgress = function() return true, "engine_path_moving" end,
                },
            },
        }
        T.load("ProjectHoomans", "shared", "PNC/Core/Pathing/PNC_EnginePathPlanner/PNC_EnginePathPlanner_Pump.lua")
        local pRec = {
            id = "npc_pump",
            presenceState = "live",
            runtime = {
                -- Scheduler already stamped lastIntentPumpFrame = 42 on this tick.
                pathing = { lastIntentPumpFrame = 42 },
                localNavigation = {
                    provider = "engine_path",
                    nativeActive = true,
                    controllerMode = "behavior2_move",
                    lastPumpAt = 0,
                    lastBehaviorUpdateAt = 0,
                },
            },
        }
        local okPump, pumpState = PNC.EnginePathPlanner.Pump(pRec, nativeBody, "zombie_update")
        T.equal(behaviorUpdates, 1,
            "OnZombieUpdate still pumps behavior2:update() when scheduler already stamped lastIntentPumpFrame on the same tick")
        T.equal(pRec.runtime.pathing.lastNativePumpFrame, 42,
            "native pump records lastNativePumpFrame independently")
        T.truthy(pumpState ~= "native_duplicate_pump_skipped",
            "no false native_duplicate_pump_skipped across scheduler vs zombie_update")

        -- 4. Detour grace in recordNativeMove defers timeout while physically stepping along active path2.
        local warnings = 0
        local curX = 0
        local detourZombie = {
            getX = function() return curX end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
            getPath2 = function() return {} end,
            getActionStateName = function() return "walktoward" end,
        }
        PNC = {
            Core = {
                Now = function() return now end,
                Distance = function(ax, ay, bx, by)
                    local dx, dy = (ax - bx), (ay - by)
                    return math.sqrt(dx * dx + dy * dy)
                end,
            },
            Const = { ORDER_CAMP = "camp" },
            PathService = {
                Internal = {
                    Core = {
                        Now = function() return now end,
                        Distance = function(ax, ay, bx, by)
                            local dx, dy = (ax - bx), (ay - by)
                            return math.sqrt(dx * dx + dy * dy)
                        end,
                    },
                    PROGRESS_TIMEOUT_MS = 1000,
                    LOCOMOTION_VISUAL_LEASE_MS = 300,
                    describeGoal = function() return "10,0,0" end,
                    logMoveWarning = function() warnings = warnings + 1 end,
                    isAtGoal = function() return false end,
                    tryNativeStallPassage = function() return false, nil end,
                    completeMove = function() return true, "blocked" end,
                    applyHoldAnimation = function() end,
                },
            },
        }
        T.load("ProjectHoomans", "shared", "PNC/Core/Pathing/PNC_PathService/Motion/PNC_PathService_MotionNativeProgress.lua")
        local lane = {
            goal = { x = 10, y = 0, z = 0, mode = "walk", stopDistance = 0.5 },
            intentReason = "horde_pull_kite",
            requestedOrder = "camp",
            bestGoalDistance = 10.0,
            lastGoalProgressAt = now - 1500, -- past PROGRESS_TIMEOUT_MS
            lastProgressAt = now - 1500,
            noProgressCount = 0,
        }
        -- Step sideways/away (detouring around a fence: stepDistance = 0.2, goalProgress <= 0)
        curX = -0.2
        local handled, state = PNC.PathService.Internal.recordNativeMove(
            { id = "npc_detour", runtime = {} },
            detourZombie, lane, {}, {}, now, "moving", 0, 0, 0
        )
        T.equal(handled, true, "recordNativeMove continues during detour")
        T.equal(warnings, 0, "detour grace suppresses false native_progress_timeout while stepping on path2")
        T.equal(lane.detourGraceStartedAt, now, "records detourGraceStartedAt timestamp")
    end)

    T.test("P2 restraint standardization: ConflictPolicy symmetric surrender protection, CombatConstraints surrender_mercy_hold, and Combat.IsAttackDisabled", function()
        local now = 15000
        local raider = {
            id = "npc_raider",
            alive = true,
            factionID = "fac_raiders",
            runtime = { surrenderingUntil = now + 20000 },
        }
        local companion = {
            id = "npc_comp",
            alive = true,
            factionID = "fac_player",
            attackType = "none",
            runtime = {},
        }
        PNC = {
            Core = { Now = function() return now end },
            Const = { ATTACK_TYPE_NONE = "none", TACTICAL_CLASS_HOSTILE = "hostile" },
            Factions = {
                GetFactionID = function(r) return r.factionID end,
                AreAtWar = function() return true end,
            },
            Registry = {
                Get = function(id) return id == "npc_raider" and raider or nil end,
            },
        }
        T.load("ProjectHoomans", "shared", "PNC/Core/Combat/PNC_ConflictPolicy.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Combat/PNC_Combat.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Combat/PNC_Combat_Constraints.lua")

        local stance, reason = PNC.ConflictPolicy.EvaluateRelation(companion, raider)
        T.equal(stance, "fleeing", "ConflictPolicy symmetrically holds fire on a surrendering target")
        T.equal(reason, "target_surrendering", "reports target_surrendering reason")
        T.equal(PNC.ConflictPolicy.CanAttack(companion, raider), false, "companion cannot attack surrendering target")

        T.equal(PNC.Combat.IsAttackDisabled(companion), true, "canonical Combat.IsAttackDisabled detects ATTACK_TYPE_NONE")
        companion.attackType = "auto"
        T.equal(PNC.Combat.IsAttackDisabled(companion), false, "canonical Combat.IsAttackDisabled false for auto")

        local constraint = PNC.Combat.ResolveActionConstraint(companion, { kind = "npc", id = "npc_raider" }, now)
        T.truthy(constraint ~= nil and constraint.mode == "hold_fire" and constraint.reason == "target_surrendering",
            "CombatConstraints built-in surrender_mercy_hold enforces hold_fire on cached surrendering target")
    end)

    T.test("P3 emergent horde pull -> thin -> pull hysteresis, stamina pacing, squad heading cohesion, and follower 9-tile arc", function()
        local now = 20000
        local moves = {}
        local zombieEntries = {}
        local nearbyNPCs = {}
        local ownerObj = { getX = function() return 0 end, getY = function() return 0 end, getZ = function() return 0 end }

        PNC = {
            Core = {
                Now = function() return now end,
                IsAuthority = function() return true end,
                DistanceSq = function(ax, ay, bx, by)
                    local dx = (tonumber(ax) or 0) - (tonumber(bx) or 0)
                    local dy = (tonumber(ay) or 0) - (tonumber(by) or 0)
                    return (dx * dx) + (dy * dy)
                end,
                IsManagedNPCBody = function() return false end,
                LogRecordDebug = function() end,
                Clamp = function(v, lo, hi)
                    if v < lo then return lo end
                    if v > hi then return hi end
                    return v
                end,
            },
            Perception = {
                GetZombieFrame = function() return { entries = zombieEntries } end,
                GetVisibleZombieEntries = function() return zombieEntries end,
                GetZombieCandidatesAt = function()
                    local out = {}
                    for i = 1, #zombieEntries do
                        local e = zombieEntries[i]
                        out[#out + 1] = {
                            isDead = function() return false end,
                            getX = function() return e.x end,
                            getY = function() return e.y end,
                            getZ = function() return e.z end,
                        }
                    end
                    return out
                end,
                IsAssistTargetSuppressed = function() return false end,
            },
            SpatialIndex = { QueryNPCs = function() return nearbyNPCs end },
            TraversalQuery = {
                CanOccupy = function() return true end,
                CanStep = function() return true end,
            },
            Stamina = {
                GetRatio = function(rec) return (rec.stamina.current or 100) / (rec.stamina.max or 130) end,
                CanSpendAttack = function() return true end,
            },
            Sandbox = {
                NPCZombieDamageModelEnabled = function() return true end,
                NPCZombieDamageStaminaStartRatio = function() return 0.30 end,
            },
            Equipment = {
                Describe = function()
                    return { combatModeResolved = "melee", weaponStatus = "melee_ready", hasWeapon = true }
                end,
                ApplyCombatState = function() end,
            },
            Combat = {
                TryMelee = function() return false, "target_out_of_range" end,
                PumpAttackAction = function() return false, nil end,
                FaceTarget = function() end,
            },
            BehaviorMoveIntent = {
                RequestMove = function(rec, x, y, z, mode, stopDist, reason)
                    moves[#moves + 1] = { id = rec.id, x = x, y = y, z = z, mode = mode, reason = reason }
                    return true
                end,
                Hold = function() return true end,
                ReleaseLock = function() return true end,
            },
            BehaviorCommon = {
                GetOwner = function() return ownerObj end,
                SetCombatDebug = function(rec, _, reason) rec.runtime.lastDebugReason = reason end,
                SetCombatTarget = function(rec, tgt) rec.runtime.target = tgt; return true end,
                ClearCombatTarget = function(rec) rec.runtime.target = nil end,
                HaltMovement = function() end,
                ResolveCombatApproachMode = function(_, m) return m end,
                MoveRecord = function(rec, _, x, y, z, mode, _, reason)
                    moves[#moves + 1] = { id = rec.id, x = x, y = y, z = z, mode = mode, reason = reason }
                    return true
                end,
            },
        }

        T.load("ProjectHoomans", "shared", "PNC/Core/Base/PNC_Constants.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Combat/CombatTactics/PNC_Combat_Tactics.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Combat/PNC_Combat_Engagement.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Activities/PNC_ActivityStatus.lua")

        -- 1. Dense 6-zombie horde at x = 3.5..4.5 -> NPC enters smooth committed herdPhase="pull" (walking since >= 2.8 tiles).
        zombieEntries = {
            { zombieId = "z1", x = 3.5, y = 0.0, z = 0, distSq = 12.25, visible = true },
            { zombieId = "z2", x = 3.8, y = 0.4, z = 0, distSq = 14.60, visible = true },
            { zombieId = "z3", x = 3.9, y = -0.4, z = 0, distSq = 15.37, visible = true },
            { zombieId = "z4", x = 4.2, y = 0.1, z = 0, distSq = 17.65, visible = true },
            { zombieId = "z5", x = 4.4, y = -0.3, z = 0, distSq = 19.45, visible = true },
            { zombieId = "z6", x = 4.5, y = 0.5, z = 0, distSq = 20.50, visible = true },
        }
        local gilberto = {
            id = "npc_gilberto",
            x = 0, y = 0, z = 0,
            alive = true,
            tacticalClass = "colonist",
            orderSpec = { kind = "follow" },
            presenceState = PNC.Const.PRESENCE_LIVE,
            stamina = { current = 120, max = 130 },
            health = { current = 90, max = 100, state = "normal" },
            runtime = {},
        }
        local body = { getX = function() return gilberto.x end, getY = function() return gilberto.y end }
        local packTarget = { kind = "zombie", zombieId = "z1", x = 3.5, y = 0.0, z = 0, distSq = 12.25, visible = true }
        gilberto.runtime.target = packTarget

        T.equal(PNC.CombatEngagement.Tick(gilberto, body, packTarget), true, "dense horde initiates pull")
        local rState = gilberto.runtime.combatRetreat
        T.equal(rState.herdPhase, "pull", "entered herdPhase = pull instead of left-right flank dance")
        T.equal(moves[#moves].reason, "horde_pull_kite", "issued committed horde_pull_kite move")
        T.equal(moves[#moves].mode, "walk", "stamina-smart pacing walks when closest zombie >= 2.8 tiles")
        T.truthy(rState.pullHeadingX ~= nil and rState.pullHeadingX < -0.5, "recorded westward pull heading away from horde")
        T.equal(PNC.ActivityStatus.Build(gilberto).activityId, "pulling_horde",
            "ActivityStatus reports Pulling Horde during active pull")

        -- 2. Squadmate Ora nearby inherits Gilberto's pull heading cohesion instead of scattering opposite.
        nearbyNPCs = { gilberto }
        local ora = {
            id = "npc_ora",
            x = 0, y = 2.0, z = 0,
            alive = true,
            tacticalClass = "colonist",
            presenceState = PNC.Const.PRESENCE_LIVE,
            stamina = { current = 120, max = 130 },
            health = { current = 90, max = 100, state = "normal" },
            runtime = {
                combatThreatAssessment = {
                    threatPointCount = 1,
                    threatPointsX = { 3.5 },
                    threatPointsY = { 2.0 },
                },
            },
        }
        local oraState = PNC.CombatTactics.Internal.EnsureRetreatState(ora)
        oraState.herdPhase = "pull"
        local oraRetreat = PNC.CombatTactics.Internal.BuildRetreatFromSource(ora, packTarget, 6.0, 3.5, 2.0, 0, oraState)
        T.truthy(oraRetreat ~= nil and oraRetreat.x < -3.0,
            "squadmate pulls coherently along the same westward heading as pulling ally")

        -- 3. As Gilberto pulls west, one faster straggler separates 3.5 tiles ahead of the trailing pack -> transitions pull -> thin!
        now = now + 1300
        gilberto.x = -3.0
        zombieEntries = {
            { zombieId = "z_lead", x = -0.8, y = 0.0, z = 0, distSq = 4.84, visible = true },
            { zombieId = "z2", x = 3.2, y = 0.4, z = 0, distSq = 38.6, visible = true },
            { zombieId = "z3", x = 3.5, y = -0.4, z = 0, distSq = 42.4, visible = true },
            { zombieId = "z4", x = 3.8, y = 0.1, z = 0, distSq = 46.25, visible = true },
            { zombieId = "z5", x = 4.0, y = -0.3, z = 0, distSq = 49.09, visible = true },
        }
        gilberto.runtime.combatThreatAssessment.expiresAt = 0
        rState.lastX = -1.0
        rState.lastY = 0
        rState.lastProgressAt = now
        local cont, contReason = PNC.CombatTactics.Internal.ContinueLockedRetreat(
            gilberto, body, packTarget, rState, now
        )
        T.equal(cont, false, "pull yields cleanly when a separated lead straggler appears")
        T.equal(contReason, "herd_thin_opportunity", "reports herd_thin_opportunity")
        T.equal(rState.herdPhase, "thin", "transitioned pull -> thin")
        T.equal(rState.herdThinTargetId, "z_lead", "locked onto separated lead straggler")
        T.equal(gilberto.runtime.target.zombieId, "z_lead", "updated runtime.target to lead straggler")

        -- 4. During herdPhase = "thin", melee_footwork_kite is suppressed so NPC finishes the straggler decisively.
        local repoMoved = PNC.CombatTactics.TryReposition(
            gilberto, body, gilberto.runtime.target, "melee", "cooldown_active"
        )
        T.equal(repoMoved, false, "melee_footwork_kite does not hop backward mid-kill during herdPhase=thin")

        -- 5. Follower far (> 11 tiles) from owner yields back to FollowOwner instead of pulling away forever.
        ownerObj = { getX = function() return 20 end, getY = function() return 0 end, getZ = function() return 0 end }
        rState.herdPhase = "none"
        rState.herdThinCommitUntil = 0
        zombieEntries = {
            { zombieId = "z1", x = 0.5, y = 0.0, z = 0, distSq = 12.25, visible = true },
            { zombieId = "z2", x = 0.7, y = 0.3, z = 0, distSq = 13.78, visible = true },
            { zombieId = "z3", x = 0.8, y = -0.3, z = 0, distSq = 14.53, visible = true },
            { zombieId = "z4", x = 0.9, y = 0.1, z = 0, distSq = 15.22, visible = true },
        }
        gilberto.runtime.combatThreatAssessment.expiresAt = 0
        local stillEngaged = PNC.CombatEngagement.Tick(gilberto, body, { kind = "zombie", zombieId = "z1", x = 0.5, y = 0, z = 0, distSq = 12.25, visible = true })
        T.equal(stillEngaged, false, "follower > 11 tiles from owner yields back to FollowOwner instead of pulling away")
    end)
end)

T.finish("combat.combat_herd_thinning_and_pathing")
