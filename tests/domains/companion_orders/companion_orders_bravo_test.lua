-- Consolidated ProjectHoomans domain test suite: companion_orders/companion_orders_bravo (18 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("companion_orders.companion_orders_bravo", function()
    T.test("follow_hold_budget", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "shared" } })

        local now = 1000
        local clearCalls = 0
        local haltCalls = 0
        local animationCalls = 0
        local facingCalls = 0

        PNC = {
            Core = {
                Now = function() return now end,
            },
            Const = {
                FOLLOW_HOLD_REFRESH_MS = 1000,
                FOLLOW_HOLD_FACING_INTERVAL_MS = 750,
            },
            BehaviorCompanion = { Internal = {} },
            Animation = {
                Apply = function() animationCalls = animationCalls + 1 end,
            },
            BehaviorCommon = {
                ClearCombatTarget = function(record)
                    clearCalls = clearCalls + 1
                    record.runtime.target = nil
                end,
                HaltMovement = function()
                    haltCalls = haltCalls + 1
                end,
            },
            PathService = {
                RequestAmbientFacing = function() return false end,
                RequestIdleFacing = function()
                    facingCalls = facingCalls + 1
                    return true
                end,
            },
        }

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Behaviors/BehaviorCompanion/PNC_BehaviorCompanion_Internal.lua"
        )
        local Internal = PNC.BehaviorCompanion.Internal

        local record = { runtime = {} }
        local owner = {
            getX = function() return 0 end,
            getY = function() return 0 end,
        }
        local body = {}

        Internal.HoldAndFaceOwner(
            record, body, owner, "idle_near_owner", "test_hold", now
        )
        T.equal(clearCalls, 1, "hold entered with one combat clear")
        T.equal(haltCalls, 1, "hold entered with one movement halt")
        T.equal(animationCalls, 1, "hold entered with one idle animation write")
        T.equal(facingCalls, 1, "hold entered with one facing request")

        now = 1200
        Internal.HoldAndFaceOwner(
            record, body, owner, "idle_near_owner", "test_hold", now
        )
        T.equal(clearCalls, 1, "stable hold repeated combat clear")
        T.equal(haltCalls, 1, "stable hold repeated movement halt")
        T.equal(animationCalls, 1, "stable hold repeated idle animation write")
        T.equal(facingCalls, 1, "stable hold repeated facing request")

        now = 2000
        Internal.HoldAndFaceOwner(
            record, body, owner, "idle_near_owner", "test_hold", now
        )
        T.equal(clearCalls, 1, "hold refresh repeated combat clear")
        T.equal(haltCalls, 1, "hold refresh repeated movement halt")
        T.equal(facingCalls, 2, "hold refresh did not refresh facing on schedule")

        record.runtime.target = { kind = "threat" }
        now = 2100
        Internal.HoldAndFaceOwner(
            record, body, owner, "idle_near_owner", "test_hold", now
        )
        T.equal(clearCalls, 2, "new combat target did not wake hold cleanup")

        record.runtime.pathing = { phase = "active" }
        now = 2200
        Internal.HoldAndFaceOwner(
            record, body, owner, "idle_near_owner", "test_hold", now
        )
        T.equal(haltCalls, 2, "unexpected route did not repair hold ownership")

        now = 2300
        Internal.HoldAndFaceOwner(
            record, body, owner, "idle_near_owner", "test_hold", now
        )
        T.equal(haltCalls, 2,
            "pending route cancellation was submitted repeatedly")

        record.runtime.pathing = nil
        now = 2400
        Internal.HoldAndFaceOwner(
            record, body, owner, "idle_near_owner", "test_hold", now
        )
        record.runtime.pathing = { phase = "active" }
        now = 2500
        Internal.HoldAndFaceOwner(
            record, body, owner, "idle_near_owner", "test_hold", now
        )
        T.equal(haltCalls, 3,
            "new route did not re-arm hold cancellation")
    end)

    T.test("follow_home_anchor", function()
        -- uses shared kernel T
        PNC = {
            Const = {
                ORDER_FOLLOW = "follow",
                ORDER_GUARD = "guard",
                ORDER_PATROL = "patrol",
                ORDER_HOSTILE_HUNT = "hostile_hunt",
            },
            Core = {
                Now = function() return 1234 end,
            },
        }

        T.load(T.path("ProjectHoomans", "shared",
            "PNC/Core/Orders/PNC_OrderSystem_Base.lua"))

        local normalized = PNC.OrderSystem.Normalize(
            { id = "npc-anchor", z = 0, ownerUsername = "alice" },
            {
                kind = "follow",
                ownerUsername = "alice",
                homeAnchor = {
                    baseId = "base-1",
                    x = 15,
                    y = 16,
                    z = 0,
                    radius = 2,
                    homeZoneId = "zone-1",
                    stockpileNodeId = "stockpile-1",
                },
            }
        )

        T.equal(normalized.kind, "follow", "follow order remains normalized")
        T.equal(normalized.homeAnchor.baseId, "base-1",
            "follow order retains the home base identity")
        T.equal(normalized.homeAnchor.x, 15,
            "follow order retains the home anchor x")
        T.equal(normalized.homeAnchor.y, 16,
            "follow order retains the home anchor y")
        T.equal(normalized.homeAnchor.stockpileNodeId, "stockpile-1",
            "follow order retains the stockpile access identity")
    end)

    T.test("follow_horde_steering", function()
        -- uses shared kernel T
        local LUA_ROOT =
            T.path("ProjectHoomans", "shared", "")
        T.addPackagePaths()

        local FILE =
            LUA_ROOT .. "PNC/Core/"
            .. "Behaviors/BehaviorCompanion/PNC_BehaviorCompanion.lua"

        local now = 1000
        local engageTicks = 0
        local lastMove
        local moveCalls = 0
        local haltCalls = 0
        local ownerX = 10
        local ownerMoving = true
        local ownerAttacking = false
        local nearbyZombies
        local urgentThreat
        local owner = {
            getForwardDirection = function()
                return {
                    getX = function() return 1 end,
                    getY = function() return 0 end,
                }
            end,
            getOnlineID = function() return 7 end,
            getUsername = function() return "alice" end,
            getVehicle = function() return nil end,
            getX = function() return ownerX end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
            isPlayerMoving = function() return ownerMoving end,
            isRunning = function() return false end,
            isSprinting = function() return false end,
            isAttacking = function() return ownerAttacking end,
        }

        local function zombie(x, y)
            return {
                isDead = function() return false end,
                getX = function() return x end,
                getY = function() return y end,
                getZ = function() return 0 end,
            }
        end

        local record = {
            id = "follower",
            alive = true,
            attackType = "auto",
            orderSpec = { kind = "follow" },
            ownerOnlineID = 7,
            ownerUsername = "alice",
            presenceState = "live",
            runtime = {},
            x = 0,
            y = 0,
            z = 0,
        }

        PNC = {
            Const = {
                ATTACK_TYPE_AUTO = "auto",
                ATTACK_TYPE_NONE = "none",
                ORDER_FOLLOW = "follow",
                FOLLOW_DISTANCE = 1.8,
                FOLLOW_WALK_DISTANCE = 4,
                FOLLOW_RUN_DISTANCE = 10,
                FOLLOW_SLOT_DISTANCE = 2.25,
                FOLLOW_SLOT_LATERAL = 1.15,
                FOLLOW_SLOT_ROW_DISTANCE = 0.85,
                FOLLOW_SLOT_ROW_LATERAL = 0.25,
                FOLLOW_SLOT_STOP_DISTANCE = 0.35,
                FOLLOW_INDOOR_APPROACH_DISTANCE = 1.6,
                FOLLOW_PERSONAL_SPACE_MIN = 1.25,
                FOLLOW_FORMATION_CACHE_MS = 250,
                FOLLOW_RETARGET_OWNER_DISTANCE = 0.75,
                FOLLOW_RETARGET_MAX_MS = 650,
                FOLLOW_MOVE_INTENT_EPSILON = 0.35,
                FOLLOW_MOVE_INTENT_REFRESH_MS = 1500,
                FOLLOW_OWNER_MOVE_EPSILON = 0.08,
                FOLLOW_COMBAT_LEASH_DISTANCE = 5.5,
                FOLLOW_HORDE_AVOID_RADIUS = 6.5,
                FOLLOW_HORDE_AVOID_COUNT = 3,
                FOLLOW_HORDE_NEAR_DISTANCE = 2.4,
                FOLLOW_HORDE_STEER_DISTANCE = 1.8,
                FOLLOW_HORDE_SCAN_MS = 150,
                FOLLOW_HORDE_STEER_MS = 700,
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
                IsManagedNPCBody = function() return false end,
            },
            Stealth = {
                UpdateFollowState = function() end,
                ResolveFollowMoveMode = function(_, _, ownerDist)
                    return ownerDist >= 10 and "run" or "walk"
                end,
            },
            Animation = {},
            BehaviorCommon = {
                GetOwner = function() return owner end,
                SetCombatTarget = function(current, target)
                    current.runtime.target = target
                    return true
                end,
                ClearCombatTarget = function(current)
                    current.runtime.target = nil
                end,
                MoveRecord = function(_, _, x, y, z, mode, stopDistance, reason)
                    moveCalls = moveCalls + 1
                    lastMove = {
                        x = x,
                        y = y,
                        z = z,
                        mode = mode,
                        stopDistance = stopDistance,
                        reason = reason,
                    }
                    return true
                end,
                HaltMovement = function()
                    haltCalls = haltCalls + 1
                end,
            },
            BehaviorTargeting = {
                ResolveCompanionProtectionTarget = function(_, ownerEngaged)
                    if not ownerEngaged then return nil end
                    return {
                        kind = "zombie",
                        zombieId = "zed",
                        x = ownerX - 1,
                        y = 0,
                    }
                end,
            },
            BehaviorCombat = {
                TickEngage = function()
                    engageTicks = engageTicks + 1
                end,
            },
            Perception = {
                GetZombieCandidatesAt = function()
                    return nearbyZombies or {
                        zombie(1.0, -0.5),
                        zombie(1.0, 0),
                        zombie(1.0, 0.5),
                    }
                end,
                ResolveRecentAttacker = function()
                    return urgentThreat
                end,
                FindImmediateZombieThreat = function()
                    return urgentThreat
                end,
            },
            Registry = {
                ForEach = function(callback)
                    callback(record)
                end,
            },
            TraversalQuery = {
                CanStep = function() return true end,
                CanOccupy = function() return true end,
            },
            SpatialIndex = {
                QueryZombies = function()
                    return nearbyZombies or {
                        zombie(1.0, -0.5),
                        zombie(1.0, 0),
                        zombie(1.0, 0.5),
                    }
                end,
            },
        }

        T.load(FILE)
        T.truthy(PNC.BehaviorCompanion.Tick(record, {
            getX = function() return record.x end,
            getY = function() return record.y end,
            getZ = function() return record.z end,
        }, "FollowOwner"))

        T.truthy(engageTicks == 0,
            "moving owner lost its follower to opportunistic horde combat")
        T.truthy(lastMove and lastMove.reason == "follow_owner_horde_avoidance",
            "horde-aware follow steering was not selected")
        T.truthy(math.abs(lastMove.y) > 0.5,
            "horde steering ran directly through the zombie centroid")
        T.truthy(lastMove.x > record.x,
            "horde steering stopped making progress toward the owner")
        T.truthy(lastMove.mode == "run",
            "severely separated follower did not use catch-up locomotion")

        -- Sub-tile owner movement keeps the existing path intent. The path pump still
        -- advances it, but behavior does not rebuild routing or increment revisions.
        local movesBeforeSmallStep = moveCalls
        now = now + 100
        ownerX = ownerX + 0.2
        T.truthy(PNC.BehaviorCompanion.Tick(record, {
            getX = function() return record.x end,
            getY = function() return record.y end,
            getZ = function() return record.z end,
        }, "FollowOwner"))
        T.truthy(moveCalls == movesBeforeSmallStep,
            "sub-tile owner movement rebuilt the follow intent")

        -- A nearby follower holds where it is when the owner stops. Facing changes
        -- must not make it orbit around freshly recomputed formation slots.
        now = now + 200
        ownerMoving = false
        ownerX = 2.8
        nearbyZombies = {}
        record.runtime.followHazard = nil
        record.runtime.followState.ownerSampleX = ownerX
        record.runtime.followState.ownerSampleY = 0
        record.runtime.followState.ownerSampleAt = now
        -- MP follow deliberately keeps the moving lease across a short packet gap.
        -- Advance beyond that grace before asserting the true stationary hold.
        now = now + 500
        lastMove = nil
        local haltsBeforeStandstill = haltCalls
        T.truthy(PNC.BehaviorCompanion.Tick(record, {
            getX = function() return record.x end,
            getY = function() return record.y end,
            getZ = function() return record.z end,
        }, "FollowOwner"))
        T.truthy(lastMove == nil, "stationary owner caused formation roaming")
        T.truthy(haltCalls == haltsBeforeStandstill + 1,
            "stationary owner did not cancel the active follow path")
        T.truthy(record.runtime.followState.mode == "idle_near_owner",
            "stationary follower did not enter idle cadence")

        -- Local hazard steering must never turn a close formation correction into a
        -- long step past the owner's sampled anchor.
        record.runtime.followAvoidanceTarget = nil
        local closeSteer = PNC.BehaviorCompanion.Internal
            .ResolveHordeAwareFollowTarget(
                record,
                { x = 0.5, y = 0, z = 0, stopDistance = 0.35 },
                0.5,
                { active = true, count = 3, repelX = 0, repelY = 1 },
                now
            )
        T.truthy(closeSteer ~= nil, "close hazard steering was not resolved")
        T.truthy(PNC.Core.Distance(record.x, record.y, closeSteer.x, closeSteer.y)
            <= 0.651, "hazard steering overshot a close follow anchor")

        -- One close zombie still sets the steering hazard active flag, but it is not
        -- a horde and must not suppress the follower's combat response.
        now = now + 200
        record.x = 6
        ownerX = 10
        ownerMoving = true
        ownerAttacking = true
        record.runtime.followHazard = nil
        nearbyZombies = {
            zombie(6.8, 0),
        }
        lastMove = nil
        T.truthy(PNC.BehaviorCompanion.Tick(record, {
            getX = function() return record.x end,
            getY = function() return record.y end,
            getZ = function() return record.z end,
        }, "FollowOwner"))
        T.truthy(engageTicks == 1,
            "a single nearby zombie was mistaken for a horde and delayed combat")
        T.truthy(lastMove == nil,
            "single-zombie combat response was overwritten by follow movement")

        -- Once the owner's short combat intent expires, a passive nearby zombie must
        -- not drag the follower into an opportunistic chase.
        now = now + 1600
        ownerAttacking = false
        record.runtime.followState.ownerEngagedUntil = 0
        record.runtime.target = nil
        record.runtime.nextTargetReassessAt = 0
        lastMove = nil
        local engagesBeforePassive = engageTicks
        T.truthy(PNC.BehaviorCompanion.Tick(record, {
            getX = function() return record.x end,
            getY = function() return record.y end,
            getZ = function() return record.z end,
        }, "FollowOwner"))
        T.truthy(engageTicks == engagesBeforePassive,
            "passive nearby zombie pulled follower out of formation")
        T.truthy(lastMove ~= nil,
            "passive follower did not resume formation movement")

        -- A stationary owner is still the follower's priority once the companion
        -- reaches its combat leash. Otherwise an idle player lets followers chase
        -- targets indefinitely and disappear from the formation.
        now = now + 200
        ownerMoving = false
        ownerAttacking = false
        record.x = 0
        ownerX = 10
        record.runtime.followHazard = nil
        record.runtime.target = { kind = "zombie", zombieId = "zed" }
        nearbyZombies = { zombie(0.8, 0) }
        lastMove = nil
        local engagesBeforeLeash = engageTicks
        T.truthy(PNC.BehaviorCompanion.Tick(record, {
            getX = function() return record.x end,
            getY = function() return record.y end,
            getZ = function() return record.z end,
        }, "FollowOwner"))
        T.truthy(engageTicks == engagesBeforeLeash,
            "far follower chased combat while its owner was stationary")
        T.truthy(lastMove ~= nil and string.find(
            tostring(lastMove.reason),
            "follow_owner",
            1,
            true
        ), "far follower did not resume its owner catch-up")

        -- A direct attacker is the sole exception to the owner leash. The companion
        -- must defend itself immediately even while badly separated from the owner.
        now = now + 200
        record.runtime.recentThreat = { kind = "zombie" }
        urgentThreat = {
            kind = "zombie",
            zombieId = "direct_attacker",
            x = record.x + 1,
            y = record.y,
            threatening = true,
        }
        local engagesBeforeDefense = engageTicks
        T.truthy(PNC.BehaviorCompanion.Tick(record, {
            getX = function() return record.x end,
            getY = function() return record.y end,
            getZ = function() return record.z end,
        }, "FollowOwner"))
        T.truthy(engageTicks == engagesBeforeDefense + 1,
            "direct self-defense was blocked by the owner leash")
        T.truthy(record.runtime.followState.mode == "combat_self_defense",
            "direct attacker did not short-circuit follow movement")
    end)

    T.test("follow_interior", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "shared" } })

        local queryFile = T.path("ProjectHoomans", "shared", "PNC/Core/")
            .. "Pathing/PNC_TraversalQuery.lua"
        local companionInternalFile = T.path("ProjectHoomans", "shared", "PNC/Core/")
            .. "Behaviors/BehaviorCompanion/PNC_BehaviorCompanion_Internal.lua"
        local formationFile = T.path("ProjectHoomans", "shared", "PNC/Core/")
            .. "Behaviors/BehaviorCompanion/PNC_BehaviorCompanion_FollowFormation.lua"

        local playerRegion = {}
        local ownerSquare
        local slotSquare
        local record

        local function square(x, y, indoor, region)
            return {
                getX = function() return x end,
                getY = function() return y end,
                getZ = function() return 0 end,
                isInARoom = function() return indoor end,
                getRoom = function() return nil end,
                getBuilding = function() return nil end,
                getIsoWorldRegion = function() return region end,
            }
        end

        ownerSquare = square(5, 5, true, playerRegion)
        slotSquare = square(3, 5, false, nil)

        getCell = function()
            return {
                getGridSquare = function(_, x, y)
                    if x == 5 and y == 5 then return ownerSquare end
                    if x == 3 and y == 5 then return slotSquare end
                    return nil
                end,
            }
        end

        PNC = {
            Core = {
                Now = function() return 1000 end,
            },
            Const = {
                ORDER_FOLLOW = "follow",
                FOLLOW_SLOT_DISTANCE = 2.25,
                FOLLOW_SLOT_LATERAL = 1.15,
                FOLLOW_SLOT_ROW_DISTANCE = 0.85,
                FOLLOW_SLOT_ROW_LATERAL = 0.25,
                FOLLOW_SLOT_STOP_DISTANCE = 0.35,
                FOLLOW_INDOOR_APPROACH_DISTANCE = 1.6,
            },
            Registry = {
                ForEach = function(callback)
                    callback(record)
                end,
            },
            BehaviorCompanion = { Internal = {} },
        }

        T.load(queryFile)
        T.load(companionInternalFile)
        T.load(formationFile)

        local owner = {
            getX = function() return 5.5 end,
            getY = function() return 5.5 end,
            getZ = function() return 0 end,
            getForwardDirection = function()
                return {
                    getX = function() return 1 end,
                    getY = function() return 0 end,
                }
            end,
            getSquare = function() return ownerSquare end,
        }

        record = {
            id = "follow-interior",
            ownerOnlineID = 7,
            ownerUsername = "alice",
            orderSpec = { kind = "follow" },
            runtime = {},
        }

        local target = PNC.BehaviorCompanion.Internal.ResolveFollowSlot(
            record,
            owner,
            false
        )
        T.equal(target.x, owner:getX(),
            "player-built indoor follow target uses the owner square")
        T.equal(target.y, owner:getY(),
            "player-built indoor follow target keeps the owner row")
        T.equal(target.stopDistance, 1.6,
            "indoor follow approach uses the bounded approach distance")
        T.equal(target.indoorApproach, true,
            "player-built indoor boundary marks an indoor approach")
    end)

    T.test("follow_move_mode", function()
        -- uses shared kernel T
        local FILE =
            T.path("ProjectHoomans", "shared", "PNC/Core/")
            .. "Stealth/PNC_Stealth.lua"

        local sneaking = false
        local running = false
        local owner = {
            isDead = function() return false end,
            isSneaking = function() return sneaking end,
            isRunning = function() return running end,
            isSprinting = function() return false end,
            getVehicle = function() return nil end,
        }

        PNC = {
            Const = {
                FOLLOW_WALK_DISTANCE = 4,
                FOLLOW_RUN_DISTANCE = 10,
                FOLLOW_CATCHUP_EXIT_DISTANCE = 6,
                FOLLOW_HORDE_AVOID_COUNT = 3,
            },
            Core = {},
        }

        T.load(FILE)

        local record = {
            runtime = {
                followState = {
                    ownerMoving = false,
                },
                -- Discovery policy must not silently rewrite locomotion posture.
                stealthActive = true,
                ownerSneaking = false,
            },
        }

        T.truthy(
            PNC.Stealth.ResolveFollowMoveMode(record, owner, 2, 2, 0)
                == "walk",
            "shared stealth flag forced a normal follower to sneak"
        )
        T.truthy(
            PNC.Stealth.ResolveFollowMoveMode(record, owner, 5, 5, 0)
                == "walk",
            "follower ran for an ordinary formation gap"
        )
        T.truthy(
            PNC.Stealth.ResolveFollowMoveMode(record, owner, 11, 11, 0)
                == "run",
            "follower did not run for severe separation"
        )
        T.truthy(
            PNC.Stealth.ResolveFollowMoveMode(record, owner, 7, 7, 0)
                == "run",
            "catch-up hysteresis released too early"
        )
        T.truthy(
            PNC.Stealth.ResolveFollowMoveMode(record, owner, 5, 5, 0)
                == "walk",
            "catch-up mode did not exit near the owner"
        )

        sneaking = true
        record.runtime.stealthActive = false
        T.truthy(
            PNC.Stealth.ResolveFollowMoveMode(record, owner, 2, 2, 0)
                == "sneak",
            "follower did not mirror a sneaking owner"
        )

        sneaking = false
        running = true
        T.truthy(
            PNC.Stealth.ResolveFollowMoveMode(record, owner, 2, 2, 0)
                == "walk",
            "nearby follower mirrored running and created locomotion churn"
        )
        T.truthy(
            PNC.Stealth.ResolveFollowMoveMode(record, owner, 5, 5, 0)
                == "run",
            "trailing follower did not catch a running owner"
        )
    end)

    T.test("follow_native_failure", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "shared" } })

        local now = 1000
        local fallbackCalls = 0
        local completeCalls = 0
        local warningCalls = 0
        local invalidateCalls = 0

        PNC = {
            Core = {
                Now = function() return now end,
                Distance = function(x1, y1, x2, y2)
                    local dx = (tonumber(x1) or 0) - (tonumber(x2) or 0)
                    local dy = (tonumber(y1) or 0) - (tonumber(y2) or 0)
                    return math.sqrt((dx * dx) + (dy * dy))
                end,
            },
            Const = {
                ORDER_FOLLOW = "follow",
                ENGINE_PATH_FALLBACK_COOLDOWN_MS = 5000,
                FOLLOW_PATH_BLOCKED_COOLDOWN_MS = 1200,
                FOLLOW_NATIVE_REPATH_JITTER_MS = 350,
            },
            NavigationRouter = {
                ActivateFallback = function()
                    fallbackCalls = fallbackCalls + 1
                    return true
                end,
            },
            EnginePathPlanner = {
                Invalidate = function()
                    invalidateCalls = invalidateCalls + 1
                    return true
                end,
            },
            PathService = { Internal = {} },
        }

        local Internal = PNC.PathService.Internal
        Internal.Core = PNC.Core
        Internal.clearNativeGoalBlock = function(lane)
            lane.nativeFailureCount = 0
        end
        Internal.describeGoal = function(goal)
            return tostring(goal.x) .. "," .. tostring(goal.y)
        end
        Internal.logMoveWarning = function()
            warningCalls = warningCalls + 1
        end
        Internal.tryNativeStallPassage = function()
            return false
        end
        Internal.applyHoldAnimation = function() end
        Internal.isAtGoal = function()
            return false
        end
        Internal.PROGRESS_TIMEOUT_MS = 100
        Internal.noteNativeGoalFailure = function()
            error("follow native failure must recover before the goal circuit breaker")
        end
        Internal.completeMove = function()
            completeCalls = completeCalls + 1
            return true, "blocked"
        end

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Pathing/PNC_PathService/Motion/PNC_PathService_MotionNativeProgress.lua"
        )

        local body = {
            getX = function() return 10.5 end,
            getY = function() return 10.5 end,
            getZ = function() return 0 end,
        }
        local goal = { x = 4.5, y = 10.5, z = 0 }
        local record = { id = "follow-retry-a", runtime = {} }
        local lane = {
            goal = goal,
            intentReason = "follow_owner_walk",
            requestedOrder = "follow",
            navigationProvider = "engine_path",
            lastProgressAt = now,
            lastGoalProgressAt = now,
        }
        local navigation = {}

        local handled, state = Internal.recordNativeMove(
            record,
            body,
            lane,
            navigation,
            PNC.EnginePathPlanner,
            now,
            "engine_path_failed",
            body:getX(),
            body:getY(),
            body:getZ()
        )

        T.truthy(handled and state == "native_repath",
            "follow native failure did not request a native replan")
        T.equal(fallbackCalls, 0,
            "follow native failure incorrectly activated fake locomotion")
        T.equal(completeCalls, 0,
            "follow native failure incorrectly completed the move as blocked")
        T.equal(warningCalls, 0,
            "follow native replan emitted an unbounded warning")
        T.equal(invalidateCalls, 1,
            "follow native failure did not invalidate the stale native request")
        T.truthy(lane.goal == goal,
            "follow native replan discarded the active owner goal")
        T.truthy(lane.ownerMode == "native_backoff",
            "follow native replan did not retain native lane ownership")
        T.equal(lane.navigationProvider, "engine_path",
            "follow native replan changed the movement provider")
        local firstBackoffUntil = lane.nativeBackoffUntil
        T.truthy(firstBackoffUntil >= now + 1200,
            "follow native replan did not establish its cooldown")
        T.truthy(firstBackoffUntil <= now + 1550,
            "follow native replan jitter exceeded its configured bound")

        -- A second failure inside the same cooldown must not invalidate the same
        -- Behavior2 request again. The lane remains owned by the native backoff.
        now = now + 100
        local duplicateHandled, duplicateState = Internal.recordNativeMove(
            record,
            body,
            lane,
            navigation,
            PNC.EnginePathPlanner,
            now,
            "engine_path_failed",
            body:getX(),
            body:getY(),
            body:getZ()
        )
        T.truthy(duplicateHandled and duplicateState == "native_repath_backoff",
            "duplicate follow native failure escaped its cooldown")
        T.equal(invalidateCalls, 1,
            "duplicate follow native failure invalidated Behavior2 again")
        T.equal(lane.nativeBackoffUntil, firstBackoffUntil,
            "duplicate follow native failure changed the active cooldown")

        local stalledLane = {
            goal = goal,
            intentReason = "follow_owner_walk",
            requestedOrder = "follow",
            navigationProvider = "engine_path",
            lastProgressAt = 0,
            lastGoalProgressAt = 0,
        }
        local stalledHandled, stalledState = Internal.recordNativeMove(
            record,
            body,
            stalledLane,
            navigation,
            PNC.EnginePathPlanner,
            now,
            "native_path_moving",
            body:getX(),
            body:getY(),
            body:getZ()
        )
        T.truthy(stalledHandled and stalledState == "native_repath",
            "follow native stall did not request a native replan")
        T.equal(fallbackCalls, 0,
            "follow native stall incorrectly activated fake locomotion")
        T.equal(completeCalls, 0,
            "follow native stall incorrectly completed the move")
        T.truthy(stalledLane.ownerMode == "native_backoff",
            "follow native stall did not retain native lane ownership")

        -- A third distinct route revision inside the MP failure window must stop
        -- recycling Behavior2 forever and use the bounded local fallback.
        now = now + 2000
        local thirdLane = {
            goal = { x = 3.5, y = 10.5, z = 0 },
            intentReason = "follow_owner_run",
            requestedOrder = "follow",
            navigationProvider = "engine_path",
            lastProgressAt = now,
            lastGoalProgressAt = now,
        }
        local thirdHandled, thirdState = Internal.recordNativeMove(
            record,
            body,
            thirdLane,
            navigation,
            PNC.EnginePathPlanner,
            now,
            "engine_path_failed",
            body:getX(),
            body:getY(),
            body:getZ()
        )
        T.truthy(thirdHandled and thirdState == "native_path_fallback",
            "repeated MP follow failures across revisions never escaped native pathing")
        T.equal(fallbackCalls, 1,
            "repeated follow-native failures did not activate bounded fallback")
        T.equal(record.runtime.followState.nativeFailureStreak, 0,
            "follow failure streak was not reset after fallback activation")

        -- A companion retains ORDER_FOLLOW while combat temporarily owns movement.
        -- That standing order must not make a combat slot/kite/fire-lane failure use
        -- FollowOwner's special retry loop.
        Internal.noteNativeGoalFailure = function() return false end
        local combatLane = {
            goal = { x = 6, y = 10.5, z = 0 },
            intentReason = "closing_to_melee_slot",
            requestedOrder = "follow",
            navigationProvider = "engine_path",
            lastProgressAt = now,
            lastGoalProgressAt = now,
        }
        local invalidatesBeforeCombat = invalidateCalls
        local combatHandled, combatState = Internal.recordNativeMove(
            record,
            body,
            combatLane,
            navigation,
            PNC.EnginePathPlanner,
            now,
            "engine_path_failed",
            body:getX(),
            body:getY(),
            body:getZ()
        )
        T.truthy(combatHandled and combatState == "engine_path_failed",
            "combat failure on a follower used the FollowOwner recovery lane")
        T.equal(combatLane.followNativeRecoveryCount, nil,
            "combat movement inherited FollowOwner retry state")
        T.equal(combatLane.nativeBackoffUntil, nil,
            "combat movement inherited FollowOwner native backoff")
        T.equal(invalidateCalls, invalidatesBeforeCombat,
            "combat failure was immediately recycled as a follow replan")

        -- Generic combat recovery is allowed to fall back after repeated no-progress
        -- timeouts rather than circling forever on Behavior2 replans.
        combatLane.lastGoalProgressAt = 0
        combatLane.lastProgressAt = 0
        combatLane.noProgressCount = 1
        now = now + 3000
        local timeoutHandled, timeoutState = Internal.recordNativeMove(
            record,
            body,
            combatLane,
            navigation,
            PNC.EnginePathPlanner,
            now,
            "native_path_moving",
            body:getX(),
            body:getY(),
            body:getZ()
        )
        T.truthy(timeoutHandled and timeoutState == "native_path_fallback",
            "stalled combat movement on a follower did not use generic fallback")
        T.equal(fallbackCalls, 2,
            "stalled follower combat never escaped the native path timeout loop")
    end)

    T.test("follow_stop_native_cancel", function()
        -- uses shared kernel T
        PNC = {
            Core = { Now = function() return 1000 end },
            Const = { PRESENCE_LIVE = "live" },
            PathService = {},
            BehaviorMoveIntent = {
                Hold = function(record, reason)
                    record.runtime.moveIntent = {
                        kind = "hold",
                        reason = reason,
                    }
                end,
            },
            EnginePathPlanner = {
                Invalidate = function(record, reason, body)
                    record.runtime.localNavigation.nativeActive = false
                    record.runtime.localNavigation.invalidatedReason = reason
                    body.path2 = nil
                    return true
                end,
            },
            Equipment = {},
            Combat = {},
            NavigationRouter = {},
        }

        T.load("ProjectHoomans", "shared",
            "PNC/Core/Behaviors/PNC_Behavior_Common.lua")

        local body = { path2 = {} }
        local navigation = {
            provider = "engine_path",
            nativeActive = true,
        }
        local record = {
            presenceState = PNC.Const.PRESENCE_LIVE,
            runtime = { localNavigation = navigation },
        }

        PNC.BehaviorCommon.HaltMovement(record, body, "follow_hold")

        T.equal(record.runtime.moveIntent.kind, "hold",
            "follow stop did not publish a hold intent")
        T.equal(navigation.invalidatedReason, "follow_hold",
            "follow stop did not invalidate the native route")
        T.falsy(navigation.nativeActive,
            "follow stop left native movement active")
        T.falsy(body.path2,
            "follow stop left path2 attached to the body")
    end)

    T.test("follower_abandonment", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local SHARED = T.path("ProjectHoomans", "shared", "")
        local SERVER = T.path("ProjectHoomans", "server", "")

        local player = {
            getUsername = function() return "Mara" end,
            getOnlineID = function() return 4 end,
        }
        local body = {
            isDead = function() return false end,
            getX = function() return 0 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
        }
        local relationship = {
            approval = 20,
            respect = 10,
            familiarity = 4,
            state = "familiar",
        }
        local emitted = {}
        local sent = {}
        local dirty = {}

        PNC = {
            Core = {
                IsAuthority = function() return true end,
                ResolvePlayerByOnlineID = function() return nil end,
                ResolvePlayerByUsername = function() return player end,
            },
            Const = { ORDER_FOLLOW = "follow" },
            BehaviorCommon = {
                GetOwner = function() return player end,
                IsActiveFollowCombatTarget = function(record)
                    local target = record.runtime and record.runtime.target
                    local state = record.runtime and record.runtime.followState
                    if record.orderSpec.kind ~= "follow"
                        or not target
                        or (target.kind ~= "zombie" and target.kind ~= "npc")
                        or not state
                        or state.mode ~= "combat"
                    then
                        return nil
                    end
                    return target, target.kind, "follow_combat_mode"
                end,
            },
            Registry = {
                MarkDirty = function(record, domain)
                    dirty[#dirty + 1] = { id = record.id, domain = domain }
                    return true
                end,
            },
            EntityRef = {
                ForNPC = function(id) return "npc:" .. tostring(id) end,
            },
            PlayerCharacters = {
                GetEntityKey = function() return "player:account:character-1" end,
            },
            SocialEvents = {
                Emit = function(event)
                    emitted[#emitted + 1] = event
                    return { ok = true, eventID = event.id }
                end,
            },
            Relationships = {
                Get = function() return relationship end,
            },
            VanillaEmoteInteractions = {
                ResolveNPCType = function() return "colonist" end,
                ResolveRelationshipTier = function() return "familiar" end,
            },
            Network = {
                SendConversationRelationshipForNPC = function(
                    _, npcID, reason, context
                )
                    sent[#sent + 1] = {
                        npcID = npcID,
                        reason = reason,
                        context = context,
                    }
                    return true
                end,
            },
            SocialGreeting = {
                GREETING_RADIUS = 10,
                CanPlayerMeetNPC = function() return true, "visible", 0 end,
            },
            PerformanceScalingDiagnostics = {
                IsFollowerAbandonmentAuditEnabled = function() return false end,
                LogFollowerAbandonment = function() end,
            },
        }

        T.load(SHARED .. "PNC/Core/Relationships/PNC_EntityRef.lua")
        T.load(SERVER .. "PNC/Social/PNC_FollowerAbandonmentService.lua")

        local Service = PNC.FollowerAbandonment
        local record = {
            id = "npc-follower",
            alive = true,
            ownerUsername = "Mara",
            ownerOnlineID = 4,
            presenceRevision = 7,
            orderSpec = { kind = "follow" },
            runtime = {
                target = { kind = "zombie", zombieId = 812 },
                followState = { mode = "combat" },
            },
        }

        local captured, marker = Service.CaptureAtRangeExit(record, body, 25)
        T.equal(captured, true,
            "follow combat departure captures an abandonment: "
                .. tostring(marker and marker.eventID or marker))
        T.equal(marker.hostileKind, "zombie", "capture records zombie hostility")
        T.equal(marker.relationshipApplied, true,
            "capture applies the relationship event immediately")
        T.equal(#emitted, 1, "capture emits one canonical social event")
        T.equal(emitted[1].type, "abandoned_in_combat",
            "capture reuses the existing abandonment relationship definition")
        T.equal(emitted[1].context.detection, "follow_range_exit",
            "capture records the lightweight follow-range detection source")

        require("tests.dialogue_test_loader").loadAll()
        local delivered, deliveryReason = Service.TryDeliver(
            player,
            record,
            body,
            26,
            { meetingEligible = true }
        )
        T.equal(delivered, true, "return meeting delivers the pending commentary")
        T.equal(deliveryReason, "delivered", "delivery reports its terminal result")
        T.equal(#sent, 1, "return meeting sends one relationship presentation")
        T.equal(
            sent[1].context.ambientFlavor.speechEventID,
            "social.follower_abandoned_zombie",
            "zombie departure selects zombie return flavor"
        )
        T.truthy(sent[1].context.ambientFlavor.semanticOwned,
            "zombie departure is explicitly semantic-owned")
        T.truthy(sent[1].context.ambientFlavor.text,
            "zombie departure carries selected semantic text")
        T.truthy(sent[1].context.ambientFlavor.responsePlanID,
            "zombie departure carries response-plan provenance")
        T.truthy(sent[1].context.ambientFlavor.factRefs,
            "zombie departure carries event fact references")
        T.equal(record.followerAbandonment, nil,
            "delivered marker is cleared and cannot repeat")
        T.equal(Service.HasPending(record), false,
            "one-shot return commentary no longer remains pending")

        record.runtime.target = { kind = "npc", id = "hostile-2" }
        record.runtime.followState.mode = "combat"
        record.presenceRevision = 8
        local capturedNPC, markerNPC = Service.CaptureAtRangeExit(record, body, 30)
        T.equal(capturedNPC, true, "hostile NPC departure is also captured")
        T.equal(markerNPC.hostileKind, "npc",
            "capture distinguishes hostile NPC targets from zombies")
        local deliveredNPC = Service.TryDeliver(
            player,
            record,
            body,
            31,
            { meetingEligible = true }
        )
        T.equal(deliveredNPC, true, "hostile NPC return commentary is delivered")
        T.equal(
            sent[2].context.ambientFlavor.speechEventID,
            "social.follower_abandoned_hostile_npc",
            "hostile NPC departure selects hostile NPC return flavor"
        )
        T.truthy(sent[2].context.ambientFlavor.semanticOwned,
            "hostile NPC departure is explicitly semantic-owned")
        T.truthy(sent[2].context.ambientFlavor.text,
            "hostile NPC departure carries selected semantic text")

        record.runtime.target = { kind = "player", id = "other-player" }
        record.runtime.followState.mode = "combat"
        record.presenceRevision = 9
        local ignored = Service.CaptureAtRangeExit(record, body, 40)
        T.equal(ignored, false, "player targets do not count as hostile abandonment")
        T.equal(Service.HasPending(record), false,
            "ignored non-hostile target leaves no pending marker")
    end)

    T.test("follower_presence_diagnostics", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local definitions = {}
        local logCount = 0

        PNC = {
            Core = {
                LogInfo = function() logCount = logCount + 1 end,
            },
        }
        PsychopatzCore = {
            DebugSettings = {
                Register = function(definition)
                    definitions[definition.id] = definition
                end,
                IsEnabled = function() return false end,
            },
        }

        local Diagnostics = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Diagnostics/PNC_PerformanceScalingDiagnostics.lua"
        )
        local definition = definitions["ProjectHoomans.FollowerPresenceAudit"]

        T.truthy(definition, "follower presence setting was registered")
        T.falsy(definition.defaultEnabled, "follower audit defaults off")
        T.truthy(definition.runtimeMutable, "follower audit is runtime mutable")
        T.falsy(
            Diagnostics.IsFollowerPresenceAuditEnabled(),
            "follower audit starts disabled"
        )
        T.falsy(
            Diagnostics.LogFollowerPresence("disabled", { "unexpected=true" }),
            "disabled follower audit does not log"
        )
        T.equal(logCount, 0, "disabled follower audit does not call the logger")

        definition.apply(true)
        T.truthy(
            Diagnostics.IsFollowerPresenceAuditEnabled(),
            "follower audit applies at runtime"
        )
        T.truthy(
            Diagnostics.LogFollowerPresence("enabled", { "expected=true" }),
            "enabled follower audit logs"
        )
        T.equal(logCount, 1, "enabled follower audit emits one log")

        local beforeBoundedBurst = logCount
        for i = 1, 40 do
            Diagnostics.LogFollowerPresence("client_presence_position", {
                "npc=npc-" .. tostring(i),
            })
        end
        T.equal(
            logCount - beforeBoundedBurst,
            8,
            "position audit is capped per time window"
        )
        T.truthy(
            (Diagnostics.FollowerPresenceAuditBudget.dropped or 0) > 0,
            "bounded follower audit records dropped events without logging them"
        )

        definition.apply(false)
        T.falsy(
            Diagnostics.IsFollowerPresenceAuditEnabled(),
            "follower audit can be disabled at runtime"
        )
        T.falsy(
            Diagnostics.LogFollowerPresence("disabled_again", { "unexpected=true" }),
            "disabled follower audit remains silent"
        )
        T.equal(logCount, 9, "disabled follower audit has no logger overhead")

        local traversalDefinition = definitions["ProjectHoomans.PresenceTraversalAudit"]
        T.truthy(traversalDefinition, "presence traversal setting was registered")
        T.falsy(traversalDefinition.defaultEnabled, "traversal audit defaults off")
        T.truthy(traversalDefinition.runtimeMutable, "traversal audit is runtime mutable")
        T.falsy(
            Diagnostics.IsPresenceTraversalAuditEnabled(),
            "traversal audit starts disabled"
        )
        traversalDefinition.apply(true)
        T.truthy(
            Diagnostics.IsPresenceTraversalAuditEnabled(),
            "traversal audit applies at runtime"
        )
        T.truthy(
            Diagnostics.LogPresenceTraversal("enabled", { "expected=true" }),
            "enabled traversal audit logs"
        )
        T.equal(logCount, 10, "enabled traversal audit emits one log")
        traversalDefinition.apply(false)
        T.falsy(
            Diagnostics.IsPresenceTraversalAuditEnabled(),
            "traversal audit can be disabled at runtime"
        )
    end)

    T.test("human_npc_safeguards", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "shared" } })

        local LIVE_BODY_FILE = T.path("ProjectHoomans", "shared", "PNC/Core/Pathing/PNC_LiveBodyControl.lua")
        local SHARED_THREAT_FILE = T.path(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Perception/PNC_HumanNPCThreatSafeguards.lua"
        )
        local CLIENT_FILE = T.path("ProjectHoomans", "client", "PNC/PNC_ClientHumanNPCSafeguards.lua")
        local SLEEP_PATCH_FILE = T.path("ProjectHoomans", "client", "PNC/Patches/PNC_HumanNPCSleepPatch.lua")

        local function makeList(values)
            return {
                size = function() return #values end,
                get = function(_, index) return values[index + 1] end,
                contains = function(_, value)
                    for _, entry in ipairs(values) do
                        if entry == value then return true end
                    end
                    return false
                end,
                add = function(_, value)
                    values[#values + 1] = value
                    return true
                end,
            }
        end

        local stopped = {}
        local voicePrefix
        local useless = false
        local uselessWrites = 0
        local nativeCorpseDragFlag = false
        local noTeeth = false
        local zombiesDontAttack = false
        local vanillaTarget = {}
        local actionState = "idle"
        local modData = { PNC_NPC = true }
        local variables = {}
        local managedRecord
        local nativeFramePumps = 0
        local registryFindCalls = 0
        local emitter = {
            stopSoundByName = function(_, name)
                stopped[#stopped + 1] = name
            end,
            stopAll = function()
                error("maintenance must not stop intentional NPC sounds")
            end,
        }
        local descriptor = {
            setVoicePrefix = function(_, value) voicePrefix = value end,
        }
        local managedBody = {
            getModData = function() return modData end,
            getDescriptor = function() return descriptor end,
            getEmitter = function() return emitter end,
            setUseless = function(_, value)
                uselessWrites = uselessWrites + 1
                useless = value
            end,
            isUseless = function() return useless end,
            setNoTeeth = function(_, value) noTeeth = value end,
            setZombiesDontAttack = function(_, value)
                zombiesDontAttack = value
            end,
            setVariable = function(_, key, value) variables[key] = value end,
            isNoTeeth = function() return noTeeth end,
            getTarget = function() return vanillaTarget end,
            setTarget = function(_, value) vanillaTarget = value end,
            clearAggroList = function() end,
            setAttackedBy = function() end,
            isReanimatedForGrappleOnly = function() return nativeCorpseDragFlag end,
            setReanimatedForGrappleOnly = function(_, value) nativeCorpseDragFlag = value end,
            getX = function() return 2 end,
            getY = function() return 2 end,
            getZ = function() return 0 end,
            isZombie = function() return true end,
            isAlive = function() return true end,
            isDead = function() return false end,
            getActionStateName = function() return actionState end,
            isRemoteZombie = function() return true end,
            setBumpFall = function(_, value)
                if value == false and actionState == "bumped" then
                    actionState = "idle"
                end
            end,
            changeState = function()
                actionState = "idle"
            end,
        }

        ZombieIdleState = {
            instance = function() return "idle_state" end,
        }

        PNC = {
            Core = {
                Now = function() return 1000 end,
                IsAuthority = function() return true end,
                IsManagedNPCBody = function(body)
                    local data = body and body.getModData and body:getModData() or nil
                    return data and data.PNC_NPC == true or false
                end,
            },
            Registry = {
                FindRecordByZombie = function()
                    registryFindCalls = registryFindCalls + 1
                    return managedRecord
                end,
            },
            EnginePathPlanner = {
                PumpFrame = function()
                    nativeFramePumps = nativeFramePumps + 1
                end,
            },
        }

        local zombieUpdateHandler
        Events = {
            OnZombieUpdate = {
                Remove = function() end,
                Add = function(handler) zombieUpdateHandler = handler end,
            },
            OnGameStart = { Remove = function() end, Add = function() end },
            OnServerStarted = { Remove = function() end, Add = function() end },
        }

        T.load(LIVE_BODY_FILE)

        zombieUpdateHandler({
            getModData = function() return {} end,
        })
        T.equal(
            registryFindCalls,
            0,
            "ordinary zombie update reached the managed NPC registry"
        )

        isClient = function() return true end
        managedBody.lastRemoteUpdate = 500
        T.falsy(PNC.LiveBodyControl.RefreshNativeRemoteHeartbeat(managedBody),
            "unsupported managed remote heartbeat bridge remained active")
        T.equal(managedBody.lastRemoteUpdate, 500,
            "managed remote heartbeat compatibility hook mutated a Java field")
        isClient = function() return false end

        T.equal(PNC.LiveBodyControl.SuppressZombieSounds(managedBody), true,
            "specific zombie channels suppressed")
        T.equal(voicePrefix, "NotAZombie", "human voice prefix")
        T.equal(#stopped, 6, "all Build 42 zombie voice variants stopped")

        PNC.LiveBodyControl.MaintainHumanizedBody(managedBody, 1000)
        T.equal(useless, true, "humanized useless flag reasserted")
        T.equal(noTeeth, true, "humanized no-teeth fail-safe reasserted")
        T.equal(vanillaTarget, nil, "humanized vanilla target cleared")
        T.equal(variables.NoLungeAttack, true,
            "humanized carrier did not retain the native lunge gate")
        T.equal(zombiesDontAttack, true,
            "humanized carrier remained available to native zombie targeting")
        T.equal(#stopped, 12, "first maintenance suppresses voices")
        local writesAfterInitialMaintenance = uselessWrites
        PNC.LiveBodyControl.MaintainHumanizedBody(managedBody, 1100)
        T.equal(#stopped, 12, "voice suppression is cadence bounded")
        T.equal(
            uselessWrites,
            writesAfterInitialMaintenance,
            "body safety rewrote Java flags before maintenance was due"
        )
        PNC.LiveBodyControl.MaintainHumanizedBody(managedBody, 1300)
        T.equal(#stopped, 18, "voice suppression repeats after cooldown")
        T.equal(
            uselessWrites,
            writesAfterInitialMaintenance,
            "audio cadence triggered a full body safety rewrite"
        )

        -- The native carrier can expose a gender/speed-specific channel and a cached
        -- hurt channel that are not covered by the six stable voice names.
        local stoppedBeforeDynamicChannels = #stopped
        local silentHurtSound
        descriptor.getVoicePrefix = function() return "MaleZombie" end
        managedBody.getVoiceSoundName = function()
            return "MaleZombieSprinterVoiceB"
        end
        managedBody.getBiteSoundName = function()
            return "MaleZombieSprinterBiteB"
        end
        managedBody.getHurtSound = function()
            return "MaleZombieHurt"
        end
        managedBody.setHurtSound = function(_, value)
            silentHurtSound = value
        end
        T.truthy(PNC.LiveBodyControl.SuppressZombieSounds(managedBody),
            "dynamic zombie channels were not suppressed")
        T.equal(#stopped, stoppedBeforeDynamicChannels + 21,
            "dynamic and cached zombie channels were not fully suppressed")
        T.equal(silentHurtSound, "NotAZombieHurt",
            "native hurt channel was not replaced with the silent prefix")

        actionState = "turnalerted"
        T.truthy(
            PNC.LiveBodyControl.SuppressZombieState(
                managedBody,
                nil,
                1000,
                true
            ),
            "turn-alerted zombie state must be suppressed"
        )
        T.equal(variables.TurnAlertedValue, "",
            "body safety cleared TurnAlertedValue when suppressing turnalerted")

        modData.PNC_BumpActionLease = true
        modData.PNC_BumpActionLeaseUntil = 2000
        modData.PNC_BumpKeepUseless = true
        local writesBeforeActionMaintenance = uselessWrites
        PNC.LiveBodyControl.MaintainHumanizedBody(managedBody, 1400)
        T.equal(
            uselessWrites,
            writesBeforeActionMaintenance,
            "active animation lease repeated setUseless and reset ActionContext"
        )
        actionState = "bumped"
        PNC.LiveBodyControl.ApplyHumanizedBodyFlags(managedBody)
        T.equal(
            actionState,
            "bumped",
            "direct humanization cancelled an active PNC action lease"
        )
        zombieUpdateHandler(managedBody)
        T.equal(
            actionState,
            "bumped",
            "managed safety suppressed the active PNC melee action"
        )
        modData.PNC_BumpActionLease = nil
        modData.PNC_BumpActionLeaseUntil = nil
        modData.PNC_BumpKeepUseless = nil

        actionState = "attack"
        zombieUpdateHandler(managedBody)
        T.equal(
            actionState,
            "idle",
            "vanilla zombie attack graph retained locomotion ownership"
        )

        useless = false
        noTeeth = false
        nativeCorpseDragFlag = true
        vanillaTarget = {}
        zombieUpdateHandler(managedBody)
        T.equal(useless, true, "zombie update repairs persisted useless flag")
        T.equal(noTeeth, true, "zombie update repairs persisted teeth flag")
        T.equal(nativeCorpseDragFlag, false,
            "zombie update repairs leaked native corpse-drag flag")
        T.equal(vanillaTarget, nil, "zombie update clears persisted target")
        T.equal(zombiesDontAttack, true,
            "zombie update keeps native targeting closed for the managed shell")

        vanillaTarget = {}
        variables.NoLungeAttack = false
        PNC.LiveBodyControl.SuppressVanillaIntent(managedBody, true)
        T.equal(vanillaTarget, nil, "native intent suppression retained its target")
        T.equal(variables.NoLungeAttack, true,
            "native intent suppression left the carrier able to lunge")

        managedRecord = {
            runtime = {
                localNavigation = {
                    provider = "engine_path",
                    nativeActive = true,
                    serverMovementLease = true,
                },
            },
        }
        useless = true
        zombieUpdateHandler(managedBody)
        T.equal(useless, false,
            "multiplayer native movement lease was stomped by body safety")
        T.equal(nativeFramePumps, 1,
            "multiplayer native route was not advanced from zombie update")
        managedRecord.runtime.localNavigation.controllerMode = "behavior2_move"
        managedRecord.runtime.localNavigation.serverMovementLease = false
        useless = false
        zombieUpdateHandler(managedBody)
        T.equal(useless, true,
            "single-player Behavior2 route lost Bandits useless-body isolation")
        T.equal(nativeFramePumps, 2,
            "single-player Behavior2 route was not manually frame-pumped")
        PNC.Core.IsAuthority = function() return false end
        useless = false
        PNC.LiveBodyControl.EnforceManagedSafety(managedBody, "client_replica")
        T.equal(useless, true,
            "client replica inherited the server's native movement lease")
        PNC.Core.IsAuthority = function() return true end
        managedRecord = nil

        -- A managed IsoZombie must never retain an engine-owned passage state. PNC's
        -- scripted traversal action is the only allowed owner of a fence crossing.
        actionState = "climbfence"
        managedRecord = { runtime = { pathing = {} } }
        zombieUpdateHandler(managedBody)
        T.equal(actionState, "idle",
            "unowned managed fence state was not recovered")
        actionState = "climbfence"
        managedRecord.runtime.pathing.traversalAction = { kind = "fence_climb" }
        zombieUpdateHandler(managedBody)
        T.equal(actionState, "climbfence",
            "owned scripted fence state was interrupted by native safety")
        managedRecord = nil

        -- Seating owns the native carrier after entry. A stale turn-alerted state is
        -- reset without broadening the normal global suppressed-state policy.
        actionState = "turnalerted"
        useless = false
        vanillaTarget = {}
        managedRecord = {
            runtime = {
                facilityActivity = {
                    seating = true,
                    seatEntered = true,
                    phase = "SEATED",
                },
            },
        }
        modData.PNC_BumpActionLease = true
        modData.PNC_BumpActionLeaseUntil = 10000
        modData.PNC_BumpRequestedType = "PNC_SitChair"
        modData.PNC_BumpKeepUseless = false
        zombieUpdateHandler(managedBody)
        T.equal(actionState, "idle",
            "seated carrier retained the native turn-alerted state")
        T.equal(useless, true,
            "seated carrier did not retain human-shell isolation")
        T.equal(vanillaTarget, nil,
            "seated carrier retained a native target")
        T.equal(modData.PNC_BumpKeepUseless, true,
            "seated chair lease was allowed to restore engine movement ownership")
        local seatPresentationKind, seatPresentationReason =
            PNC.LiveBodyControl.ResolveStationaryPresentation(managedRecord, 1000)
        T.equal(seatPresentationKind, "seat",
            "stationary presentation resolver lost the active seat owner")
        T.equal(seatPresentationReason, "seated_safety",
            "stationary presentation resolver lost the seat safety reason")
        modData.PNC_BumpActionLease = nil
        modData.PNC_BumpActionLeaseUntil = nil
        modData.PNC_BumpRequestedType = nil
        modData.PNC_BumpKeepUseless = nil
        managedRecord = nil

        -- Sleeping owns the native carrier just like a chair. Repair a stale legacy
        -- sleep lease and a vanilla alert/path state without suppressing ordinary
        -- combat outside the sleep presentation.
        actionState = "pathfind"
        useless = false
        vanillaTarget = {}
        managedRecord = {
            runtime = {
                facilityActivity = {
                    capability = "sleep",
                    sleepSceneActive = true,
                    phase = "SLEEPING",
                    arrivalSettled = true,
                },
            },
        }
        modData.PNC_BumpActionLease = true
        modData.PNC_BumpActionLeaseUntil = 10000
        modData.PNC_BumpRequestedType = "PNC_Sleep"
        modData.PNC_BumpKeepUseless = false
        zombieUpdateHandler(managedBody)
        T.equal(actionState, "idle",
            "sleeping carrier retained the native pathfinding state")
        T.equal(useless, true,
            "sleeping carrier did not retain human-shell isolation")
        T.equal(vanillaTarget, nil,
            "sleeping carrier retained a native target")
        T.equal(modData.PNC_BumpKeepUseless, true,
            "sleep lease was allowed to restore engine movement ownership")
        managedRecord.runtime.threatGuard = { active = true }
        T.truthy(
            PNC.LiveBodyControl.IsPresentationCombatActive(managedRecord, 1000),
            "generic presentation combat includes the threat-guard lease"
        )
        T.truthy(
            PNC.LiveBodyControl.IsPresentationCombatActive(managedRecord, 1000),
            "sleep combat includes the threat-guard lease"
        )
        local sleepPresentationKind, sleepPresentationReason =
            PNC.LiveBodyControl.ResolveStationaryPresentation(managedRecord, 1000)
        T.falsy(sleepPresentationKind,
            "active threat guard displaces the sleep presentation owner")
        T.falsy(sleepPresentationReason,
            "active threat guard removes the sleep safety reason")
        modData.PNC_BumpActionLease = nil
        modData.PNC_BumpActionLeaseUntil = nil
        modData.PNC_BumpRequestedType = nil
        modData.PNC_BumpKeepUseless = nil
        managedRecord = nil

        local panic = 2
        local visibleZombies = 0
        local chasingZombies = 0
        local veryCloseZombies = 0
        local stats = {
            get = function() return panic end,
            getNumVisibleZombies = function() return visibleZombies end,
            getNumChasingZombies = function() return chasingZombies end,
            getNumVeryCloseZombies = function() return veryCloseZombies end,
            set = function(_, _, value) panic = value return true end,
            setNumVisibleZombies = function(_, value) visibleZombies = value end,
            setLastNumberChasingZombies = function(_, value) chasingZombies = value end,
        }
        setmetatable(stats, {
            __newindex = function(_, field)
                error("unsupported Stats field write: " .. tostring(field))
            end,
        })
        local spottedValues = {}
        local lastSpottedValues = {}
        local speed = 1
        local multiplier = 1
        local speedButtonCalls = 0
        local controls = {
            getCurrentGameSpeed = function() return speed end,
            SetCurrentGameSpeed = function(_, value) speed = value end,
            ButtonClicked = function(_, name)
                speedButtonCalls = speedButtonCalls + 1
                if name == "Play" then
                    speed = 1
                    multiplier = 1
                elseif name == "Fast Forward x 1" then
                    speed = 2
                    multiplier = 5
                elseif name == "Fast Forward x 2" then
                    speed = 3
                    multiplier = 20
                elseif name == "Wait" then
                    speed = 4
                    multiplier = 40
                end
            end,
        }
        local originalButtonClicked = controls.ButtonClicked
        local player = {
            getPlayerNum = function() return 0 end,
            getStats = function() return stats end,
            getSpottedList = function() return makeList(spottedValues) end,
            getLastSpotted = function() return makeList(lastSpottedValues) end,
            getEmitter = function()
                return {
                    stopSoundByName = function()
                        error("human-NPC safeguard must not cut player audio")
                    end,
                }
            end,
            getX = function() return 0 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
            getCell = function()
                return {
                    getZombieList = function()
                        return makeList({ managedBody })
                    end,
                }
            end,
            isJustMoved = function() return false end,
            isPlayerMoving = function() return false end,
            isAiming = function() return false end,
            isAttacking = function() return false end,
            isOnFire = function() return false end,
            isDead = function() return false end,
            updateLOS = function()
                visibleZombies = 0
                chasingZombies = 0
                veryCloseZombies = 0
                for _, body in ipairs(spottedValues) do
                    local excluded = body.isReanimatedForGrappleOnly
                        and body:isReanimatedForGrappleOnly()
                    if body.isZombie and body:isZombie() and not excluded then
                        visibleZombies = visibleZombies + 1
                        veryCloseZombies = veryCloseZombies + 1
                        speed = 1
                        multiplier = 1
                    end
                end
            end,
        }

        CharacterStat = { PANIC = "panic" }
        instanceof = function(body, className)
            return className == "IsoZombie" and body and body.isZombie and body:isZombie()
        end
        Events = {
            OnPlayerUpdate = { Add = function() end },
            OnTick = { Add = function() end },
            OnCreatePlayer = { Add = function() end },
            OnResetLua = { Add = function() end },
        }
        PNC.ClientPresenceSync = { BodyByID = {} }
        UIManager = { getSpeedControls = function() return controls end }
        getSpecificPlayer = function() return player end
        getNumActivePlayers = function() return 1 end
        isClient = function() return false end

        T.load(SHARED_THREAT_FILE)
        T.load(CLIENT_FILE)

        -- Establish a pre-NPC panic baseline.
        PNC.ClientHumanNPCSafeguards.OnPlayerUpdate(player)
        zombieUpdateHandler(managedBody)
        T.falsy(nativeCorpseDragFlag,
            "NPC maintenance does not inherit a native threat LOS lease")
        player:updateLOS()
        PNC.ClientHumanNPCSafeguards.OnTick()
        panic = 5
        visibleZombies = 3
        chasingZombies = 2
        veryCloseZombies = 1
        nativeCorpseDragFlag = false
        spottedValues[1] = managedBody
        PNC.ClientPresenceSync.BodyByID.npc_1 = managedBody
        nativeCorpseDragFlag = true

        PNC.ClientHumanNPCSafeguards.OnPlayerUpdate(player)
        player:updateLOS()
        PNC.ClientHumanNPCSafeguards.OnTick()
        T.equal(panic, 2, "false NPC zombie panic increase removed")
        T.equal(visibleZombies, 0, "false visible zombie count removed")
        T.equal(chasingZombies, 0, "false chasing zombie count removed")
        T.equal(veryCloseZombies, 0, "false very-close zombie count recalculated")
        T.equal(nativeCorpseDragFlag, false,
            "temporary LOS exclusion releases the native corpse-drag flag")
        T.equal(lastSpottedValues[1], managedBody, "human body pre-seeded as already spotted")

        local normalZombie = {
            getModData = function() return {} end,
            isZombie = function() return true end,
            isAlive = function() return true end,
            isDead = function() return false end,
        }
        spottedValues[2] = normalZombie
        panic = 6
        visibleZombies = 2
        chasingZombies = 2
        veryCloseZombies = 2
        PNC.ClientHumanNPCSafeguards.OnPlayerUpdate(player)
        player:updateLOS()
        PNC.ClientHumanNPCSafeguards.OnTick()
        T.equal(panic, 6, "real zombie panic remains untouched")
        T.equal(visibleZombies, 1, "real zombie visible count survives exact recount")
        T.equal(veryCloseZombies, 1, "real zombie close count survives exact recount")

        spottedValues[2] = nil
        controls:ButtonClicked("Fast Forward x 2")
        local playerSpeedButtonCalls = speedButtonCalls
        PNC.ClientHumanNPCSafeguards.OnPlayerUpdate(player)
        player:updateLOS()
        PNC.ClientHumanNPCSafeguards.OnTick()
        T.equal(speed, 3, "managed human body does not cancel fast-forward")
        T.equal(multiplier, 20, "managed human body preserves vanilla multiplier")
        T.equal(speedButtonCalls, playerSpeedButtonCalls + 1,
            "post-LOS safeguard restores requested fast-forward")
        T.equal(controls.ButtonClicked, originalButtonClicked,
            "safeguard leaves Java-owned method untouched")

        controls:ButtonClicked("Play")
        PNC.ClientHumanNPCSafeguards.OnPlayerUpdate(player)
        player:updateLOS()
        PNC.ClientHumanNPCSafeguards.OnTick()
        T.equal(speed, 1, "explicit normal speed remains selected")

        spottedValues[2] = normalZombie
        controls:ButtonClicked("Fast Forward x 2")
        PNC.ClientHumanNPCSafeguards.OnPlayerUpdate(player)
        player:updateLOS()
        PNC.ClientHumanNPCSafeguards.OnTick()
        T.equal(speed, 1, "ordinary zombie still cancels fast-forward")
        spottedValues[2] = nil
        PNC.ClientHumanNPCSafeguards.OnResetLua()
        T.equal(controls.ButtonClicked, originalButtonClicked,
            "Lua reset leaves Java-owned method untouched")

        local sleepAllowed
        ISWorldObjectContextMenu = {
            onSleepWalkToComplete = function()
                sleepAllowed = stats:getNumVisibleZombies() <= 0
                    and stats:getNumChasingZombies() <= 0
                    and stats:getNumVeryCloseZombies() <= 0
            end,
        }
        package.preload["ISUI/ISWorldObjectContextMenu"] = function()
            return ISWorldObjectContextMenu
        end
        package.loaded["PNC/PNC_ClientHumanNPCSafeguards"] =
            PNC.ClientHumanNPCSafeguards
        T.load(SLEEP_PATCH_FILE)

        visibleZombies = 1
        veryCloseZombies = 1
        ISWorldObjectContextMenu.onSleepWalkToComplete(0, {})
        T.equal(sleepAllowed, true, "managed human body does not block sleep")

        spottedValues[2] = normalZombie
        visibleZombies = 2
        veryCloseZombies = 2
        ISWorldObjectContextMenu.onSleepWalkToComplete(0, {})
        T.equal(sleepAllowed, false, "ordinary zombie still blocks sleep")
    end)

    T.test("map_actor_companion_palette", function()
        -- Verifies ProjectHoomans' unified CoreActorMap decorator resolves companion,
        -- colonist, hostile, neutral, and dead colors from Hoomans client state even
        -- when PsychopatzCore's canonical projection entry carries no Hoomans-private
        -- fields, while preserving DynamicTrading trader styling and server-side
        -- per-player visibility culling.
        -- uses shared kernel T
        T.addPackagePaths()

        isClient = function() return false end
        isServer = function() return true end

        PNC = PNC or {}
        PNC.Const = {
            TACTICAL_CLASS_COLONIST = "colonist",
            TACTICAL_CLASS_NEUTRAL = "neutral",
            TACTICAL_CLASS_HOSTILE = "hostile",
            ORDER_FOLLOW = "follow",
            PRESENCE_CORPSE = "corpse",
        }

        local coreActors = {
            {
                actorID = "npc_follower",
                label = "Anton patz",
                provider = "ProjectHoomans",
                providerState = "live",
                presenceState = "live",
                position = { x = 100, y = 100, z = 0 },
                factionID = "faction_player",
            },
            {
                actorID = "npc_colonist",
                label = "Jarvis patz",
                provider = "ProjectHoomans",
                providerState = "live",
                presenceState = "live",
                position = { x = 110, y = 100, z = 0 },
                factionID = "faction_player",
            },
            {
                actorID = "core_actor_camped_tod",
                label = "Tod patz",
                provider = "ProjectHoomans",
                providerState = "abstract",
                presenceState = "abstract",
                position = { x = 115, y = 100, z = 0 },
                factionID = "faction_player",
            },
            {
                actorID = "npc_hostile",
                label = "Raider Bob",
                provider = "ProjectHoomans",
                providerState = "live",
                presenceState = "live",
                position = { x = 120, y = 100, z = 0 },
                factionID = "faction_raiders",
            },
            {
                actorID = "npc_neutral",
                label = "Wandering Joe",
                provider = "ProjectHoomans",
                providerState = "live",
                presenceState = "live",
                position = { x = 130, y = 100, z = 0 },
                factionID = "faction_neutrals",
            },
            {
                actorID = "npc_trader",
                label = "Merchant Ada",
                provider = "DynamicTrading",
                providerState = "abstract",
                presenceState = "abstract",
                position = { x = 140, y = 100, z = 0 },
                factionID = "faction_traders",
            },
        }

        PNC.ClientState = {
            snapshots = {
                npc_follower = {
                    id = "npc_follower",
                    recruited = true,
                    colonyOwned = true,
                    tacticalClass = "colonist",
                    orderKind = "follow",
                    alive = true,
                },
                npc_colonist = {
                    id = "npc_colonist",
                    recruited = true,
                    colonyOwned = true,
                    tacticalClass = "colonist",
                    orderKind = "guard",
                    alive = true,
                },
                npc_camped_tod = {
                    id = "npc_camped_tod",
                    coreActorID = "core_actor_camped_tod",
                    recruited = true,
                    colonyOwned = true,
                    tacticalClass = "colonist",
                    orderKind = "camp",
                    alive = true,
                },
                npc_hostile = {
                    id = "npc_hostile",
                    recruited = false,
                    tacticalClass = "hostile",
                    alive = true,
                },
                npc_neutral = {
                    id = "npc_neutral",
                    recruited = false,
                    tacticalClass = "neutral",
                    alive = true,
                },
            },
        }

        local fakeClient = {
            Selection = {},
            RequestActorsIfDue = function() return false, "not_due" end,
            ListActors = function() return coreActors end,
            GetTracked = function() return nil end,
            SetSelected = function() end,
            SetHighlighted = function() end,
            SetTracked = function() end,
        }
        package.preload["PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldClient"] =
            function() return fakeClient end
        package.preload["PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldMapHover"] =
            function() return { Update = function() end, Hide = function() end } end
        package.preload["PsychopatzCore/UI/Map/PsychopatzMapHost"] =
            function()
                return {
                    Overlays = { Register = function() end },
                    Events = { Register = function() end },
                    Contexts = { Register = function() end },
                }
            end

        PsychopatzCore = PsychopatzCore or {}
        getTimestampMs = function() return 5000 end

        local CoreActorMap = require
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldActorMap"
        local Palette = require "PNC/Presentation/PNC_NPCTypePalette"
        require "PNC/UI/Map/PNC_MapActorPresentation"

        -- Register a mock DynamicTrading trader decorator at priority 100 to verify
        -- both mods share CoreActorMap cleanly without overriding each other.
        local TRADER_COLOR = { r = 0.20, g = 0.85, b = 0.95, a = 1.0 }
        CoreActorMap.RegisterDecorator("DynamicTrading:Trader", {
            priority = 100,
            decorate = function(entry, style)
                if entry.actorID == "npc_trader" then
                    style.color = TRADER_COLOR
                    style.hoverMetadata = { traderID = "trader:1" }
                end
                return style
            end,
        })

        local markers = CoreActorMap.BuildMarkers()
        local byID = {}
        for _, m in ipairs(markers) do byID[m.actorID] = m end

        local function assertColor(actual, expected, label)
            T.truthy(actual, label .. " missing color")
            T.equal(actual.r, expected.r, label .. " r")
            T.equal(actual.g, expected.g, label .. " g")
            T.equal(actual.b, expected.b, label .. " b")
        end

        assertColor(byID.npc_follower.color, Palette.COLORS.follower,
            "following companion must render bright green (not yellow)")
        assertColor(byID.npc_colonist.color, Palette.COLORS.colonist,
            "colony-owned colonist must render dark green (not yellow)")
        assertColor(byID.core_actor_camped_tod.color, Palette.COLORS.colonist,
            "abstract camped colonist with separate coreActorID must render dark green (not yellow)")
        assertColor(byID.npc_hostile.color, Palette.COLORS.hostile,
            "hostile NPC must render red")
        assertColor(byID.npc_neutral.color, Palette.COLORS.neutral,
            "neutral NPC must render yellow")
        assertColor(byID.npc_trader.color, TRADER_COLOR,
            "DynamicTrading trader must keep trader color via shared CoreActorMap")

        -- Regression: a recruited follower who is STILL a member of a DynamicTrading
        -- trader group (e.g., settlement faction trader record.m) must render bright
        -- green for its owning player, while in MP another player's recruited colonist
        -- must NOT render green for the local player.
        coreActors[#coreActors + 1] = {
            actorID = "npc_recruited_dt_member",
            position = { x = 100, y = 200, z = 0 },
        }
        PNC.ClientState.snapshots["npc_recruited_dt_member"] = {
            id = "npc_recruited_dt_member",
            recruited = true,
            colonyOwned = true,
            orderKind = "follow",
            ownerUsername = "alice",
        }
        CoreActorMap.RegisterDecorator("DynamicTrading:Trader", {
            priority = 100,
            decorate = function(entry, style)
                if entry.actorID == "npc_trader" or entry.actorID == "npc_recruited_dt_member" then
                    style.color = TRADER_COLOR
                    style.hoverMetadata = { traderID = "trader:settlement_1" }
                end
                return style
            end,
        })
        CoreActorMap.InvalidateCache()
        local markers2 = CoreActorMap.BuildMarkers()
        local byID2 = {}
        for _, m in ipairs(markers2) do byID2[m.actorID] = m end
        assertColor(byID2.npc_recruited_dt_member.color, Palette.COLORS.follower,
            "local player's recruited follower in a DT trader group must render bright green (not yellow)")

        -- MP ownership check: when local player is 'bob', alice's recruited colonist
        -- must NOT render green.
        local origIsClient = isClient
        local origGetPlayer = getPlayer
        isClient = function() return true end
        getPlayer = function() return { getUsername = function() return "bob" end } end
        CoreActorMap.InvalidateCache()
        local markersMP = CoreActorMap.BuildMarkers()
        local byIDMP = {}
        for _, m in ipairs(markersMP) do byIDMP[m.actorID] = m end
        assertColor(byIDMP.npc_recruited_dt_member.color, TRADER_COLOR,
            "in MP, another player's colonist in a DT trader group must not render green for local player")
        isClient = origIsClient
        getPlayer = origGetPlayer

        -- Regression: trader decoration must never override hostile or dead NPC types.
        coreActors[#coreActors + 1] = {
            actorID = "npc_hostile_in_dt",
            position = { x = 110, y = 210, z = 0 },
        }
        coreActors[#coreActors + 1] = {
            actorID = "npc_dead_in_dt",
            position = { x = 120, y = 220, z = 0 },
        }
        PNC.ClientState.snapshots["npc_hostile_in_dt"] = {
            id = "npc_hostile_in_dt",
            tacticalClass = "hostile",
            alive = true,
        }
        PNC.ClientState.snapshots["npc_dead_in_dt"] = {
            id = "npc_dead_in_dt",
            tacticalClass = "neutral",
            alive = false,
        }
        CoreActorMap.RegisterDecorator("DynamicTrading:Trader", {
            priority = 100,
            decorate = function(entry, style)
                if entry.actorID == "npc_trader"
                    or entry.actorID == "npc_hostile_in_dt"
                    or entry.actorID == "npc_dead_in_dt"
                then
                    style.color = TRADER_COLOR
                    style.hoverMetadata = { traderID = "trader:settlement_1", tradeAvailable = true }
                end
                return style
            end,
        })
        CoreActorMap.InvalidateCache()
        local markers3 = CoreActorMap.BuildMarkers()
        local byID3 = {}
        for _, m in ipairs(markers3) do byID3[m.actorID] = m end
        assertColor(byID3.npc_hostile_in_dt.color, Palette.COLORS.hostile,
            "DT trader decoration must never override hostile red")
        assertColor(byID3.npc_dead_in_dt.color, Palette.COLORS.dead,
            "DT trader decoration must never override dead gray")

        -- Relative hostility (neutral tacticalClass + hostilePlayerKeys) flips red for targeted player,
        -- even when DynamicTrading decorates the actor as a trader, while staying yellow for other players.
        local origGetPlayer = getPlayer
        getPlayer = function()
            return {
                getUsername = function() return "alice" end,
                getOnlineID = function() return 11 end,
            }
        end
        coreActors[#coreActors + 1] = {
            actorID = "npc_betrayed_dt",
            position = { x = 130, y = 230, z = 0 },
        }
        PNC.ClientState.snapshots["npc_betrayed_dt"] = {
            id = "npc_betrayed_dt",
            tacticalClass = "neutral",
            alive = true,
            hostility = {
                attackPlayers = false,
                hostilePlayerKeys = { ["user:alice"] = true },
            },
        }
        CoreActorMap.RegisterDecorator("DynamicTrading:Trader", {
            priority = 100,
            decorate = function(entry, style)
                if entry.actorID == "npc_trader"
                    or entry.actorID == "npc_hostile_in_dt"
                    or entry.actorID == "npc_dead_in_dt"
                    or entry.actorID == "npc_betrayed_dt"
                then
                    style.color = TRADER_COLOR
                    style.hoverMetadata = { traderID = "trader:settlement_1", tradeAvailable = true }
                end
                return style
            end,
        })
        CoreActorMap.InvalidateCache()
        local markersRel = CoreActorMap.BuildMarkers()
        local byIDRel = {}
        for _, m in ipairs(markersRel) do byIDRel[m.actorID] = m end
        assertColor(byIDRel.npc_betrayed_dt.color, Palette.COLORS.hostile,
            "neutral NPC hostile to local player alice renders red even with DT trader decorator")

        getPlayer = function()
            return {
                getUsername = function() return "bob" end,
                getOnlineID = function() return 22 end,
            }
        end
        CoreActorMap.InvalidateCache()
        local markersBob = CoreActorMap.BuildMarkers()
        local byIDBob = {}
        for _, m in ipairs(markersBob) do byIDBob[m.actorID] = m end
        assertColor(byIDBob.npc_betrayed_dt.color, TRADER_COLOR,
            "same NPC stays non-hostile for unaffected MP player bob")
        getPlayer = origGetPlayer

        -- Server visibility filter check (PNC_CoreSurvivorWorldPresentationAdapter)
        PNC.Registry = {
            Get = function(id)
                if id == "npc_follower" then
                    return { id = id, recruited = true, ownerUsername = "alice" }
                end
                return nil
            end,
        }
        PNC.Factions = {
            GetPlayerFaction = function() return { id = "faction_player" } end,
        }
        local Adapter = require "PNC/Director/PNC_CoreSurvivorWorldPresentationAdapter"
        local alice = {
            getUsername = function() return "alice" end,
            getX = function() return 1000 end,
            getY = function() return 1000 end,
        }
        local mockWorldRegistry = {
            GetDiscovery = function()
                return {
                    players = {
                        ["player:alice"] = {
                            entities = {
                                group = {
                                    group_discovered = { phase = 1 },
                                },
                                community = {},
                            },
                        },
                    },
                }
            end,
        }

        T.truthy(Adapter.IsVisibleToPlayer(
            { actorID = "npc_follower", factionID = "faction_player",
                position = { x = 9000, y = 9000 } },
            nil, nil, alice, mockWorldRegistry
        ), "player companion must stay visible at any distance")

        T.truthy(Adapter.IsVisibleToPlayer(
            { actorID = "npc_nearby", groupID = "group_undiscovered",
                position = { x = 1050, y = 1050 } },
            nil, nil, alice, mockWorldRegistry
        ), "nearby NPC within 120 tiles must be visible")

        T.falsy(Adapter.IsVisibleToPlayer(
            { actorID = "npc_far_hidden", groupID = "group_undiscovered",
                position = { x = 8000, y = 8000 } },
            nil, nil, alice, mockWorldRegistry
        ), "distant undiscovered group NPC must be culled server-side")

        T.truthy(Adapter.IsVisibleToPlayer(
            { actorID = "npc_far_discovered", groupID = "group_discovered",
                position = { x = 8000, y = 8000 } },
            nil, nil, alice, mockWorldRegistry
        ), "distant discovered group NPC must be visible")
    end)

    T.test("map_hover_portrait_card", function()
        -- uses shared kernel T
        local FILE = T.path(
            "PsychopatzCore",
            "client",
            "PsychopatzCore/World/SurvivorWorld/"
                .. "PsychopatzSurvivorWorldMapHoverCard.lua"
        )

        package.preload["ISUI/ISPanel"] = function() return true end
        package.preload[
            "PsychopatzCore/UI/Components/PsychopatzPortraitPanel"
        ] = function() return true end

        local Panel = {}
        Panel.__index = Panel
        function Panel:derive(name)
            local class = { Type = name }
            class.__index = class
            setmetatable(class, { __index = self })
            return class
        end
        function Panel:new(x, y, width, height)
            return setmetatable({
                x = x,
                y = y,
                width = width,
                height = height,
                children = {},
                rects = {},
                texts = {},
            }, self)
        end
        function Panel:initialise() end
        function Panel:createChildren() end
        function Panel:instantiate() self:createChildren() end
        function Panel:render() end
        function Panel:addChild(child) self.children[#self.children + 1] = child end
        function Panel:setX(value) self.x = value end
        function Panel:setY(value) self.y = value end
        function Panel:drawRect(...)
            self.rects[#self.rects + 1] = { ... }
        end
        function Panel:drawRectBorder(...) end
        function Panel:drawTextCentre(text, ...)
            self.texts[#self.texts + 1] = text
        end
        ISPanel = Panel

        local portraitTarget
        local PortraitPanel = Panel:derive("PortraitPanel")
        function PortraitPanel:new(x, y, width, height, options)
            local portrait = Panel.new(self, x, y, width, height)
            portrait.options = options
            return portrait
        end
        function PortraitPanel:setTarget(_, spec)
            portraitTarget = spec
            return true
        end

        PsychopatzCore = { UI = { PortraitPanel = PortraitPanel } }
        UIFont = { Small = "small" }
        IsoDirections = { S = "south" }

        T.load(FILE)
        local Card = PsychopatzCore.SurvivorWorldMapHoverCard
        local card = Card:new(0, 0, 128, {
            nameHeight = 24,
            badgeSize = 24,
        })
        card:initialise()
        card:instantiate()

        T.truthy(card.width == 128 and card.height == 152,
            "shared Core map hover card dimensions changed")
        T.truthy(card.portrait.options.zoom == 18
            and card.portrait.options.yOffset == -0.85
            and card.portrait.options.faceOnly == true,
            "shared Core map hover card lost the portrait preview contract")

        local entry = {
            actorID = "actor:card:one",
            name = "Mara Voss",
            organizationalFaction = {
                id = "faction:card",
                name = "Crossroads Exchange",
                role = "trader",
            },
        }
        card:setContext(entry)
        card:setTarget(nil, { actorID = entry.actorID })
        card:render()
        T.truthy(portraitTarget.actorID == entry.actorID,
            "shared Core map hover card did not bind the actor portrait")
        local sawName = false
        for _, text in ipairs(card.texts) do
            if text == "Mara Voss" then sawName = true end
        end
        T.truthy(sawName,
            "shared Core map hover card did not render the learned actor name")
        T.truthy(card.contextFaction == "Crossroads Exchange"
            and card.contextRole == "trader",
            "shared Core map hover card did not render faction/role context")
    end)

    T.test("order_transition", function()
        -- uses shared kernel T
        local LUA_ROOT =
            T.path("ProjectHoomans", "shared", "PNC/Core/")

        local resetCount = 0
        local liveBody = {}
        local facilityAbortCount = 0
        -- Lets a case model a lease that survives the first abort, which is the only
        -- state the later movement-order retry exists for.
        local keepLeaseAfterAbort = false

        PNC = {
            Const = {
                ORDER_FOLLOW = "follow",
                ORDER_GUARD = "guard",
                ORDER_CAMP = "camp",
                ORDER_PATROL = "patrol",
                ORDER_HOSTILE_HUNT = "hostile_hunt",
            },
            Core = {
                Now = function() return 1000 end,
                DeepCopy = function(value) return value end,
            },
            Registry = {
                GetLiveZombie = function(id)
                    return id == "companion" and liveBody or nil
                end,
                MarkDirty = function() end,
            },
            FacilityJobs = {
                AbortForOrderChange = function(record, _, reason)
                    T.truthy(record.orderSpec ~= nil,
                        "order abort runs while the previous order is current")
                    T.equal(reason,
                        record.orderSpec.kind == "camp"
                            and "camp_entered" or "order_changed",
                        "order abort reason")
                    facilityAbortCount = facilityAbortCount + 1
                    if not keepLeaseAfterAbort then
                        record.runtime.facilityActivity = nil
                        record.runtime.animationScene = nil
                    end
                    return true, "facility_activity_aborted"
                end,
            },
            PathService = {
                Reset = function(zombie, record)
                    T.truthy(zombie == liveBody, "wrong live body reset")
                    resetCount = resetCount + 1
                    record.runtime.pathing = nil
                    record.runtime.moveIntent = nil
                end,
            },
        }

        T.load(LUA_ROOT .. "Orders/PNC_OrderSystem.lua")
        PNC.OrderSystem.RegisterNormalizer("camp", function(_, spec)
            return { kind = "camp", campId = spec.campId,
                placementState = spec.placementState }
        end)

        local record = {
            id = "companion",
            tacticalClass = "colonist",
            anchorX = 1,
            anchorY = 2,
            anchorZ = 0,
            activeJob = "FollowOwner",
            activeBehavior = "FollowOwner:moving",
            orderSpec = { kind = "follow" },
            followerAbandonment = { eventID = "pending-follow-return" },
            runtime = {
                moveIntent = { kind = "move", x = 20, y = 20 },
                pathing = { goal = { x = 20, y = 20 } },
                target = { kind = "zombie" },
                followState = { mode = "moving" },
            },
        }

        PNC.OrderSystem.SetOrder(record, {
            kind = "guard",
            x = 4,
            y = 5,
            z = 0,
        })

        T.truthy(record.orderSpec.kind == "guard", "guard order not installed")
        T.truthy(record.orderSpec.x == 4 and record.orderSpec.y == 5,
            "guard anchor changed")
        T.truthy(resetCount == 1, "live movement lane was not reset")
        T.truthy(record.runtime.moveIntent == nil and record.runtime.pathing == nil,
            "stale follow movement survived order change")
        T.truthy(record.runtime.target == nil and record.runtime.followState == nil,
            "stale follow/combat runtime survived order change")
        T.falsy(record.followerAbandonment,
            "pending follow commentary was cleared at the order boundary")
        T.truthy(record.activeJob == nil and record.activeBehavior == nil,
            "old behavior remained active after order change")

        record.orderSpec = { kind = "facility_activity" }
        record.runtime.facilityActivity = { capability = "sleep" }
        record.runtime.animationScene = { id = "facility.sleep.floor" }

        PNC.OrderSystem.SetOrder(record, {
            kind = "follow",
            ownerUsername = "alice",
        })

        T.equal(facilityAbortCount, 1,
            "order transition aborts the active facility activity")
        T.equal(record.orderSpec.kind, "follow",
            "follow order replaces the facility activity")
        T.falsy(record.runtime.facilityActivity,
            "facility activity is gone before follow resumes")
        T.falsy(record.runtime.animationScene,
            "blocking facility scene is gone before follow resumes")

        -- A stale activity can survive with CAMP already persisted (for example after
        -- a previous wake/lease teardown). CAMP must still revoke that behavior owner
        -- and preserve the coordinator's movement lock while re-normalizing the order.
        record.orderSpec = { kind = "camp", campId = "camp:stale" }
        record.runtime.facilityActivity = { capability = "sleep" }
        record.runtime.campPlacement = { campID = "camp:stale", state = "moving" }
        PNC.OrderSystem.SetOrder(record, {
            kind = "camp", campId = "camp:stale", placementState = "moving",
        })

        T.equal(facilityAbortCount, 2,
            "camp transition aborts stale facility activity even when camp is current")
        T.equal(record.orderSpec.kind, "camp",
            "stale facility cleanup does not replace the camp order")
        T.equal(record.runtime.campPlacement.state, "moving",
            "camp placement lock survives stale facility cleanup")
        T.falsy(record.runtime.facilityActivity,
            "stale facility activity is gone before camp movement resumes")
        -- A lease that survives the first abort must be retried for a movement order:
        -- otherwise the durable order says follow while every movement request is still
        -- halted by the stationary presentation guard.
        keepLeaseAfterAbort = true
        record.orderSpec = { kind = "colony_home" }
        record.runtime.facilityActivity = { capability = "sleep" }
        record.runtime.animationScene = { id = "facility.sleep.floor" }
        local abortsBeforeRetry = facilityAbortCount
        PNC.OrderSystem.SetOrder(record, {
            kind = "follow",
            ownerUsername = "alice",
        })
        T.equal(facilityAbortCount, abortsBeforeRetry + 2,
            "a surviving facility lease is retried for a movement order")
        T.equal(record.orderSpec.kind, "follow",
            "follow order replaces the stale home order")

        -- A fallback order (no explicit kind) must not keep aborting a lease: the
        -- automatic needs route can legitimately install facility activities and a
        -- generic fallback is not a movement command.
        record.orderSpec = { kind = "colony_home" }
        record.runtime.facilityActivity = { capability = "sleep" }
        local abortsBeforeFallback = facilityAbortCount
        PNC.OrderSystem.SetOrder(record, nil)
        T.equal(facilityAbortCount, abortsBeforeFallback + 1,
            "a fallback order does not retry a surviving facility lease")
        keepLeaseAfterAbort = false
    end)

    T.test("orders_registry", function()
        -- uses shared kernel T
        local composition = T.read("ProjectHoomans", "client",
            "PNC/Composition/PNC_ClientComposition.lua")
        T.falsy(string.find(composition, "PNC/UI/Orders/", 1, true),
            "legacy Orders UI is still in the client composition")
        local commandHub = T.read("ProjectHoomans", "client",
            "PNC/UI/CommandHub/PNC_CommandHub_Registry.lua")
        local commandHubCategories = T.read("ProjectHoomans", "client",
            "PNC/UI/CommandHub/PNC_CommandHub_Registry_Categories.lua")
        T.falsy(string.find(commandHub, "PNC.OrdersUI", 1, true),
            "command hub still routes through the removed Orders UI")
        T.contains(commandHubCategories, 'openZone("lumber")',
            "chop wood is not routed through the zone editor")
        T.contains(commandHubCategories, "corpse_haul",
            "corpse haul is missing from the command hub")
        T.contains(commandHubCategories, 'openZone("fishing")',
            "fishing is not routed through the zone editor")
    end)

    T.test("presence_force_abstract_vehicle", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local now = 1000

        PNC = {
            Const = {
                PRESENCE_LIVE = "live",
                PRESENCE_ABSTRACT = "abstract",
                PRESENCE_CORPSE = "corpse",
                MATERIALIZE_DISTANCE = 28,
            },
            Core = {
                Now = function() return now end,
                DistanceSq = function(x1, y1, x2, y2)
                    local dx = x2 - x1
                    local dy = y2 - y1
                    return dx * dx + dy * dy
                end,
            },
            Presence = {
                Internal = {
                    FindNearestPlayer = function()
                        return { distSq = 4 }
                    end,
                },
            },
        }

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Presence/PNC_Presence/PNC_Presence_Decisions.lua"
        )

        local abstractPolicyRecord = {
            alive = true,
            presenceState = "abstract",
            runtime = {
                forceAbstract = true,
            },
        }
        T.truthy(
            PNC.Presence.ShouldMaterialize(abstractPolicyRecord, { distSq = 4 }),
            "legacy force-abstract flag still blocked normal proximity"
        )

        local hardAbstractRecord = {
            alive = true,
            presenceState = "abstract",
            runtime = {
                hardAbstract = true,
            },
        }
        T.falsy(
            PNC.Presence.ShouldMaterialize(hardAbstractRecord, { distSq = 4 }),
            "explicit hard-abstract lock unexpectedly materialized"
        )

        local followHandoffRecord = {
            alive = true,
            presenceState = "abstract",
            runtime = {
                hardAbstract = true,
                forceLive = true,
                abstractFollowMaterializeRequested = true,
            },
        }
        T.truthy(
            PNC.Presence.ShouldMaterialize(followHandoffRecord, { distSq = 4 }),
            "explicit follow handoff could not override force-abstract policy"
        )

        local passengerRecord = {
            alive = true,
            presenceState = "abstract",
            runtime = {
                hardAbstract = true,
                forceLive = true,
                abstractFollowMaterializeRequested = true,
                vehiclePassenger = {
                    active = true,
                    vehicleId = "vehicle:test",
                    seat = 1,
                },
            },
        }
        T.falsy(
            PNC.Presence.ShouldMaterialize(passengerRecord, { distSq = 4 }),
            "vehicle passenger was materialized by a live handoff"
        )

        passengerRecord.runtime.vehiclePassenger.active = false
        T.truthy(
            PNC.Presence.ShouldMaterialize(passengerRecord, { distSq = 4 }),
            "disembarked passenger did not become eligible for materialization"
        )
    end)

    T.test("profiler_follow_markers", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PsychopatzCore = nil
        local Bootstrap = require "PsychopatzCore/Profiler/PsychopatzProfilerBootstrap"
        Bootstrap.mode = "BASIC"
        local Profiler = require "PsychopatzCore/Profiler/PsychopatzProfiler"
        local now = 0

        local function callback(name)
            return function() return name end
        end

        Profiler.Start("BASIC", {
            nowMs = function() return now end,
            sourceType = function() return "test" end,
        })

        PNC = {
            Core = { Now = function() return now end },
            Const = { ORDER_FOLLOW = "follow", PRESENCE_LIVE = "live" },
            Server = { Internal = { ProcessRecord = callback("process_record") } },
            Registry = { Data = {}, LiveByID = {}, DirtyByID = {} },
            WorldCensus = { OrdinaryZombies = {}, ManagedBodies = {} },
            Scheduler = { PopDue = callback("pop_due"), PumpJobs = callback("pump_jobs"),
                Schedule = callback("schedule"), Buckets = {} },
            SpatialIndex = { Rebuild = callback("rebuild"), QueryZombies = callback("query_zombies"),
                UpdateNPC = callback("update_npc") },
            Perception = { GetZombieFrame = callback("zombie_frame") },
            BehaviorSystem = { Tick = callback("behavior_tick") },
            BehaviorCompanion = {
                Tick = callback("companion_dispatch"),
                Internal = {
                    TickFollowOwner = callback("follow_tick"),
                    TickAbstractFollowOwner = callback("abstract_follow_tick"),
                    UpdateOwnerMotionState = callback("owner_motion"),
                    UpdateOwnerCombatState = callback("owner_combat"),
                    AssessFollowHazards = callback("hazards"),
                    ResolveHordeAwareFollowTarget = callback("horde_steer"),
                    ResolveSampledFollowSlot = callback("sampled_slot"),
                    ResolveFollowSlot = callback("resolve_slot"),
                    TryRespondToThreat = callback("threat_response"),
                    TryRespondToImmediateThreat = callback("immediate_threat"),
                    ShouldScanFollowThreat = callback("threat_gate"),
                    HoldAndFaceOwner = callback("hold"),
                    ShouldIssueFollowMove = callback("move_gate"),
                    EnforceOwnerPersonalSpace = callback("personal_space"),
                },
                InstallProfilerWrappers = function(wrap)
                    local internal = PNC.BehaviorCompanion.Internal
                    wrap(internal, "TickFollowOwner",
                        "ProjectHoomans.Server.Update.NPC.FollowOwner.Tick")
                    wrap(internal, "TickAbstractFollowOwner",
                        "ProjectHoomans.Server.Update.NPC.FollowOwner.AbstractTick")
                    wrap(internal, "UpdateOwnerMotionState",
                        "ProjectHoomans.Server.Update.NPC.FollowOwner.OwnerMotion")
                    wrap(internal, "UpdateOwnerCombatState",
                        "ProjectHoomans.Server.Update.NPC.FollowOwner.OwnerCombat")
                    wrap(internal, "AssessFollowHazards",
                        "ProjectHoomans.Server.Update.NPC.FollowOwner.Hazards")
                    wrap(internal, "ResolveHordeAwareFollowTarget",
                        "ProjectHoomans.Server.Update.NPC.FollowOwner.HordeSteer")
                    wrap(internal, "ResolveSampledFollowSlot",
                        "ProjectHoomans.Server.Update.NPC.FollowOwner.Formation.SampledSlot")
                    wrap(internal, "ResolveFollowSlot",
                        "ProjectHoomans.Server.Update.NPC.FollowOwner.Formation.ResolveSlot")
                    wrap(internal, "TryRespondToThreat",
                        "ProjectHoomans.Server.Update.NPC.FollowOwner.ThreatResponse")
                    wrap(internal, "TryRespondToImmediateThreat",
                        "ProjectHoomans.Server.Update.NPC.FollowOwner.ImmediateThreat")
                    wrap(internal, "ShouldScanFollowThreat",
                        "ProjectHoomans.Server.Update.NPC.FollowOwner.ThreatGate")
                    wrap(internal, "HoldAndFaceOwner",
                        "ProjectHoomans.Server.Update.NPC.FollowOwner.Hold")
                    wrap(internal, "ShouldIssueFollowMove",
                        "ProjectHoomans.Server.Update.NPC.FollowOwner.MoveGate")
                    wrap(internal, "EnforceOwnerPersonalSpace",
                        "ProjectHoomans.Server.Update.NPC.FollowOwner.PersonalSpace")
                end,
            },
            MoveIntent = {
                RequestMove = callback("move_request"),
                Hold = callback("move_hold"),
            },
            PathService = {
                Pump = callback("path_pump"),
                MoveToward = callback("move_toward"),
            },
            EnginePathPlanner = {
                Invalidate = callback("native_invalidate"),
                Internal = {
                    ClearEngineRequest = callback("native_clear"),
                },
                InstallProfilerWrappers = function(wrap)
                    wrap(PNC.EnginePathPlanner.Internal, "ClearEngineRequest",
                        "ProjectHoomans.Server.Update.NPC.Pathing.NativeClear")
                end,
            },
            BehaviorRoaming = { Tick = callback("roaming_tick") },
            AutonomyExecutors = {
                RoamAmbient = {
                    Tick = callback("ambient_tick"),
                },
                RoamingSeat = {
                    Tick = callback("seat_tick"),
                },
            },
            Network = {
                BroadcastRecord = callback("broadcast"),
                BuildSnapshot = callback("full_snapshot"),
                BuildPresenceDelta = callback("presence_delta"),
                FlushRosterDeltas = callback("flush_roster"),
                QueuePeriodicRoster = callback("periodic_roster"),
                Internal = {
                    QueueBroadcastRoster = callback("queue_broadcast"),
                    CollectRecordRecipients = callback("recipients"),
                    BuildRecordPayload = callback("build_payload"),
                    SendRecordPayload = callback("send_payload"),
                },
            },
        }

        local targets = {
            { PNC.BehaviorCompanion, "Tick",
                "ProjectHoomans.Server.Update.NPC.Companion.Dispatch" },
            { PNC.BehaviorCompanion.Internal, "TickFollowOwner",
                "ProjectHoomans.Server.Update.NPC.FollowOwner.Tick" },
            { PNC.BehaviorCompanion.Internal, "TickAbstractFollowOwner",
                "ProjectHoomans.Server.Update.NPC.FollowOwner.AbstractTick" },
            { PNC.BehaviorCompanion.Internal, "UpdateOwnerMotionState",
                "ProjectHoomans.Server.Update.NPC.FollowOwner.OwnerMotion" },
            { PNC.BehaviorCompanion.Internal, "UpdateOwnerCombatState",
                "ProjectHoomans.Server.Update.NPC.FollowOwner.OwnerCombat" },
            { PNC.BehaviorCompanion.Internal, "AssessFollowHazards",
                "ProjectHoomans.Server.Update.NPC.FollowOwner.Hazards" },
            { PNC.BehaviorCompanion.Internal, "ResolveHordeAwareFollowTarget",
                "ProjectHoomans.Server.Update.NPC.FollowOwner.HordeSteer" },
            { PNC.BehaviorCompanion.Internal, "ResolveSampledFollowSlot",
                "ProjectHoomans.Server.Update.NPC.FollowOwner.Formation.SampledSlot" },
            { PNC.BehaviorCompanion.Internal, "ResolveFollowSlot",
                "ProjectHoomans.Server.Update.NPC.FollowOwner.Formation.ResolveSlot" },
            { PNC.BehaviorCompanion.Internal, "TryRespondToThreat",
                "ProjectHoomans.Server.Update.NPC.FollowOwner.ThreatResponse" },
            { PNC.BehaviorCompanion.Internal, "TryRespondToImmediateThreat",
                "ProjectHoomans.Server.Update.NPC.FollowOwner.ImmediateThreat" },
            { PNC.BehaviorCompanion.Internal, "ShouldScanFollowThreat",
                "ProjectHoomans.Server.Update.NPC.FollowOwner.ThreatGate" },
            { PNC.BehaviorCompanion.Internal, "HoldAndFaceOwner",
                "ProjectHoomans.Server.Update.NPC.FollowOwner.Hold" },
            { PNC.BehaviorCompanion.Internal, "ShouldIssueFollowMove",
                "ProjectHoomans.Server.Update.NPC.FollowOwner.MoveGate" },
            { PNC.BehaviorCompanion.Internal, "EnforceOwnerPersonalSpace",
                "ProjectHoomans.Server.Update.NPC.FollowOwner.PersonalSpace" },
            { PNC.MoveIntent, "RequestMove",
                "ProjectHoomans.Server.Update.NPC.Pathing.MoveIntent.Request" },
            { PNC.MoveIntent, "Hold",
                "ProjectHoomans.Server.Update.NPC.Pathing.MoveIntent.Hold" },
            { PNC.PathService, "MoveToward",
                "ProjectHoomans.Server.Update.NPC.Pathing.MoveToward" },
            { PNC.EnginePathPlanner, "Invalidate",
                "ProjectHoomans.Server.Update.NPC.Pathing.NativeInvalidate" },
            { PNC.EnginePathPlanner.Internal, "ClearEngineRequest",
                "ProjectHoomans.Server.Update.NPC.Pathing.NativeClear" },
            { PNC.BehaviorRoaming, "Tick",
                "ProjectHoomans.Server.Update.NPC.Roaming.Tick" },
            { PNC.AutonomyExecutors.RoamAmbient, "Tick",
                "ProjectHoomans.Server.Update.NPC.Roaming.Ambient.Tick" },
            { PNC.AutonomyExecutors.RoamingSeat, "Tick",
                "ProjectHoomans.Server.Update.NPC.Roaming.Seat.Tick" },
        }

        local originals = {}
        for i = 1, #targets do
            originals[i] = {
                callback = targets[i][1][targets[i][2]],
                returnValue = targets[i][1][targets[i][2]](),
            }
        end

        local Integration = require "PNC/Integrations/PNC_PsychopatzProfiler"
        Integration.InstallServer()

        for i = 1, #targets do
            T.equal(targets[i][1][targets[i][2]], originals[i].callback,
                targets[i][3] .. " must remain unwrapped in default coarse mode")
        end
        Profiler.Stop()

        now = 0
        Profiler.Start("BASIC", {
            nowMs = function() return now end,
            sourceType = function() return "test" end,
        }, {
            performanceDepth = "deep",
            deepDurationMs = 20000,
            capture = { performance = true },
        })
        Integration.ApplyCaptureConfig({ mode = "BASIC" })
        Integration.InstallServer()

        for i = 1, #targets do
            local owner = targets[i][1]
            local key = targets[i][2]
            local metric = targets[i][3]
            T.truthy(owner[key] ~= originals[i].callback,
                metric .. " was not installed")
            T.equal(owner[key](), originals[i].returnValue,
                metric .. " changed the wrapped return value")
        end

        now = 1000
        Profiler.Sample(1000)
        local metrics = Profiler.GetMetrics("timer", "ProjectHoomans")
        local seen = {}
        for i = 1, #metrics do seen[metrics[i].name] = true end
        for i = 1, #targets do
            T.truthy(seen[targets[i][3]], targets[i][3] .. " was not recorded")
        end

        now = 20000
        Profiler.Sample(1000)
        for i = 1, #targets do
            T.equal(targets[i][1][targets[i][2]], originals[i].callback,
                targets[i][3] .. " was not restored on deep expiry")
        end

        Profiler.Stop()
        for i = 1, #targets do
            T.equal(targets[i][1][targets[i][2]], originals[i].callback,
                targets[i][3] .. " was not restored")
        end
    end)

    T.test("shell_carrier", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.path("ProjectHoomans", "shared", "PNC/Core/")

        local store = {}
        local dirtyReasons = {}
        local registry = {
            MarkDirty = function(record, reason)
                dirtyReasons[#dirtyReasons + 1] = tostring(reason)
            end,
        }

        PNC = {
            Core = {
                GenerateID = function(prefix) return prefix .. "_carrier" end,
            },
            Const = {
                BODY_TAG_VERSION = 1,
                BODY_SHELL_VERSION = 1,
                BODY_SHELL_OUTFIT = "PNCShellCarrier",
                BODY_SHELL_CARRIER_VERSION = 1,
                HUSK_LEDGER_MAX_SHELL_CARRIERS = 256,
            },
            BodyLifecycle = {
                Internal = {
                    registry = function() return registry end,
                    mark = function() end,
                },
                GetBodyPopulationID = function(zombie)
                    return zombie and zombie.persistentId
                        and tostring(zombie.persistentId) or nil
                end,
            },
        }

        ModData = {
            getOrCreate = function() return store end,
        }

        local record = { id = "npc_carrier", runtime = {} }
        local modData = {}
        local body = {
            persistentId = 901,
            getModData = function() return modData end,
            getPersistentOutfitID = function() return 777 end,
        }

        T.load(ROOT .. "Presence/PNC_BodyLifecycle/PNC_BodyLifecycle_HuskLedger.lua")
        T.load(ROOT .. "Presence/PNC_BodyLifecycle/PNC_BodyLifecycle_LiveBodies.lua")

        T.equal(PNC.BodyLifecycle.StampLiveBody(record, body), "body_carrier",
            "carrier body lease was not created")
        T.equal(modData.PNC_ShellCarrier, "PNCShellCarrier",
            "live body did not carry the PNC-only outfit name")
        T.equal(modData.PNC_BaseOutfit, "PNCShellCarrier",
            "legacy Naked outfit was still stamped as the base outfit")
        T.equal(modData.PNC_ShellCarrierVersion, 1,
            "carrier version was not stamped")
        T.equal(record.liveBodyInstanceID, "777",
            "persistent outfit id was not captured")
        T.equal(record.liveBodyPopulationID, "901",
            "population id was not captured after body registration")
        T.truthy(PNC.BodyLifecycle.IsShellOutfitID(777),
            "persistent outfit id was not added to the shell ledger")
        T.truthy(PNC.BodyLifecycle.IsShellCarrierID(777),
            "persistent outfit id was not added to the carrier ledger")
        T.truthy(PNC.BodyLifecycle.SaveHuskLedger(), "carrier save failed")
        T.truthy(PNC.Storage.Read("PNC_HuskLedger").shellCarrierIds["777"],
            "carrier id was not persisted")
        T.equal(dirtyReasons[1], "live_body_hint",
            "carrier binding did not dirty the registry")
        T.falsy(PNC.BodyLifecycle.NoteShellCarrierID(0),
            "zero outfit id was learned as a carrier")
        T.falsy(PNC.BodyLifecycle.IsShellCarrierID(0),
            "zero outfit id was treated as a carrier")

        PNC.BodyLifecycle.NoteShellOutfitID(778)
        T.truthy(PNC.BodyLifecycle.IsShellOutfitID(778),
            "legacy shell outfit was not retained for strict matching")
        T.falsy(PNC.BodyLifecycle.IsShellCarrierID(778),
            "legacy shell outfit was promoted to a strong carrier")
        T.load(ROOT
            .. "Presence/PNC_BodyLifecycle/PNC_BodyLifecycle_Startup/"
            .. "PNC_BodyLifecycle_Startup_Identity.lua")

        local carrierBody = {
            getModData = function() return {} end,
            getPersistentOutfitID = function() return 777 end,
            isDead = function() return false end,
        }
        local legacyBody = {
            getModData = function() return {} end,
            getPersistentOutfitID = function() return 778 end,
            isDead = function() return false end,
        }
        local _, strongCarrier, weakCarrier =
            PNC.BodyLifecycle.Internal.GetLiveShellIdentity(carrierBody)
        local _, strongLegacy, weakLegacy =
            PNC.BodyLifecycle.Internal.GetLiveShellIdentity(legacyBody)
        T.truthy(strongCarrier, "learned PNC carrier was not a strong shell identity")
        T.falsy(weakCarrier, "carrier unexpectedly depended on weak useless state")
        T.falsy(strongLegacy, "unlearned outfit id was treated as a PNC shell")
        T.falsy(weakLegacy, "unlearned outfit unexpectedly became weak identity")

        for index = 1, 30 do
            PNC.BodyLifecycle.HuskLedger.shellOutfitIds["legacy_" .. tostring(index)] = true
        end
        T.truthy(PNC.BodyLifecycle.NoteShellCarrierID(779),
            "full legacy shell-outfit set blocked a new carrier id")
        T.truthy(PNC.BodyLifecycle.IsShellCarrierID(779),
            "new carrier id was not retained in its separate namespace")

        -- Engine-realistic ids: outfit index 100, variant 7, mutable hat bit.
        local male = 100 * 65536 + 7
        local female = male - 2147483648
        PNC.BodyLifecycle.NoteShellCarrierID(male)
        PNC.BodyLifecycle.NoteShellCarrierID(female + 32768)
        T.truthy(PNC.BodyLifecycle.IsShellCarrierID(male + 32768), "fallen hat lost male carrier")
        T.truthy(PNC.BodyLifecycle.IsShellCarrierID(female), "fallen hat lost female carrier")
        T.falsy(PNC.BodyLifecycle.IsShellCarrierID(male + 1), "different seed became owned")
        T.falsy(PNC.BodyLifecycle.IsShellCarrierID(male + 65536), "ordinary outfit became owned")
        -- Simulate a pre-fix saved ledger containing only the hat-on-ground form.
        PNC.BodyLifecycle.HuskLedger.shellCarrierIds[tostring(male)] = nil
        PNC.BodyLifecycle.HuskLedger.shellCarrierIds[tostring(male + 32768)] = true
        T.truthy(PNC.BodyLifecycle.IsShellCarrierID(male), "legacy hat key was not recognized")
        -- Production capacity must hold all 500 variants for both sexes across restarts.
        T.load("ProjectHoomans", "shared", "PNC/Core/Base/PNC_Constants/ReplicationBodies.lua")
        for variant = 1, 500 do
            PNC.BodyLifecycle.NoteShellCarrierID(100 * 65536 + variant)
            PNC.BodyLifecycle.NoteShellCarrierID(100 * 65536 + variant - 2147483648)
        end
        T.truthy(PNC.BodyLifecycle.IsShellCarrierID(100 * 65536 + 500), "male carrier capacity exhausted")
        T.truthy(PNC.BodyLifecycle.IsShellCarrierID(100 * 65536 + 500 - 2147483648), "female carrier capacity exhausted")
        T.truthy(PNC.BodyLifecycle.SaveHuskLedger(), "carrier reload save failed")
        PNC.BodyLifecycle.HuskLedger.loaded = false
        T.truthy(PNC.BodyLifecycle.IsShellCarrierID(male + 32768), "reloaded carrier lost hat normalization")
    end)

    T.test("sink_companion_context", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "client" } })

        local function list(values)
            return {
                size = function() return #values end,
                get = function(_, index) return values[index + 1] end,
            }
        end

        local function menu()
            local value = { options = {}, submenus = {} }
            function value:addOption(label, target, callback, argument)
                local option = { label = label, target = target,
                    callback = callback, argument = argument }
                self.options[#self.options + 1] = option
                return option
            end
            function value:addSubMenu(option, submenu)
                self.submenus[option] = submenu
            end
            return value
        end

        local requested
        local player = {}
        local square = {
            getX = function() return 1917 end,
            getY = function() return 14381 end,
            getZ = function() return 0 end,
        }
        local sink = {
            getSquare = function() return square end,
            getSprite = function() return {
                getName = function() return "fixtures_sinks_01_10" end,
            } end,
            hasFluid = function() return true end,
        }
        square.getObjects = function() return list({ sink }) end

        PNC = {
            Network = { ClientState = { snapshots = {
                parker = { id = "parker", displayName = "Parker", presenceState = "LIVE" },
            } } },
            CompanionCommands = {
                CanPlayerCommand = function(snapshot)
                    return snapshot.id == "parker"
                end,
            },
            NPCIdentityPresentation = {
                GetName = function(snapshot) return snapshot.displayName end,
            },
            Client = {
                RequestColonyAction = function(action, options)
                    requested = { action = action, options = options }
                    return true
                end,
            },
        }
        getSpecificPlayer = function() return player end
        ISContextMenu = { getNew = function() return menu() end }

        local Context = T.load("ProjectHoomans", "client",
            "PNC/UI/Context/PNC_SinkCompanionContext.lua")
        local rootMenu = menu()
        Context.BuildWorldContext(0, rootMenu, { sink }, false)
        T.equal(#rootMenu.options, 1, "right-clicking a sink adds one companion command")
        local submenu = rootMenu.submenus[rootMenu.options[1]]
        T.equal(submenu.options[1].label, "Parker",
            "the sink menu lists commandable companions")
        submenu.options[1].callback(
            submenu.options[1].target, submenu.options[1].argument)
        T.equal(requested.action, "npc_drink_at_water",
            "the sink option sends the authoritative drink action")
        T.equal(requested.options.sourceX, 1917, "the exact sink square is sent")
        T.equal(requested.options.npcID, "parker", "the chosen NPC is sent")
    end)
end)

return T.finish("companion_orders.companion_orders_bravo")
