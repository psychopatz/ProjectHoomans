-- @allow-fault-injection: isolated unit seam stubs for Phase R2 anti-deadlock straggler pivot, connected CanStep fence-corner retreat, leg-injury walk cap, no-progress watchdog, and honest activity status
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("combat.combat_deadlock_and_footwork", function()
    T.test("fence-cornered retreat uses connected CanStep BFS and never selects a tile across a chain-link fence", function()
        local now = 10000
        local moves = {}

        -- Simulate a chain-link fence along y = 0 (blocking any step across y <= 0)
        -- and x = 0 (blocking any step across x <= 0), trapping the NPC in the
        -- top-left corner at (1.5, 1.5) while a zombie approaches from (3.5, 3.5).
        local function isFenceCross(ax, ay, bx, by)
            if ay > 0 and by <= 0 then return true end
            if ax > 0 and bx <= 0 then return true end
            -- Also put a rock/bush blocking straight south-east and direct rays at 1.4..3.5 tiles
            if math.floor(bx) == 2 and math.floor(by) == 2 then return true end
            return false
        end

        PNC = {
            Core = {
                Now = function() return now end,
                IsAuthority = function() return true end,
                DistanceSq = function(ax, ay, bx, by)
                    local dx = (tonumber(ax) or 0) - (tonumber(bx) or 0)
                    local dy = (tonumber(ay) or 0) - (tonumber(by) or 0)
                    return (dx * dx) + (dy * dy)
                end,
                Clamp = function(v, lo, hi)
                    if v < lo then return lo end
                    if v > hi then return hi end
                    return v
                end,
            },
            TraversalQuery = {
                -- Far side of the chain-link fence IS occupiable grass, which previously tricked the fallback.
                CanOccupy = function(x, y)
                    if math.floor(x) == 2 and math.floor(y) == 2 then return false end
                    return true
                end,
                CanStep = function(ax, ay, _, bx, by)
                    return not isFenceCross(ax, ay, bx, by)
                end,
            },
            NPCWounds = {
                GetMobilityState = function(rec)
                    return rec._limping and { mode = "limp" } or nil
                end,
            },
            BehaviorMoveIntent = {
                RequestMove = function(rec, x, y, z, mode, stopDist, reason)
                    moves[#moves + 1] = { x = x, y = y, z = z, mode = mode, reason = reason }
                    return true
                end,
                Hold = function() return true end,
                ReleaseLock = function() return true end,
            },
        }

        T.load("ProjectHoomans", "shared", "PNC/Core/Base/PNC_Constants.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Combat/CombatTactics/PNC_Combat_Tactics.lua")

        local carroll = {
            id = "npc_carroll",
            x = 1.5, y = 1.5, z = 0,
            alive = true,
            _limping = true,
            presenceState = PNC.Const.PRESENCE_LIVE,
            stamina = { current = 100, max = 130 },
            health = { current = 20, max = 100, state = "normal" },
            runtime = {
                combatThreatAssessment = {
                    threatPointCount = 1,
                    threatPointsX = { 3.5 },
                    threatPointsY = { 3.5 },
                },
            },
        }
        local state = PNC.CombatTactics.Internal.EnsureRetreatState(carroll)
        local target = { kind = "zombie", zombieId = "z1", x = 3.5, y = 3.5, z = 0, distSq = 8 }
        local retreat = PNC.CombatTactics.Internal.BuildRetreatFromSource(
            carroll, target, 3.5, 3.5, 3.5, 0, state
        )
        T.truthy(retreat ~= nil, "cornered NPC resolves a reachable retreat tile")
        T.truthy(retreat.x > 0 and retreat.y > 0,
            "retreat point stays strictly on the playable side of both chain-link fences")

        -- Verify limping NPC downgrades run -> walk on RequestMove.
        PNC.CombatTactics.Internal.RequestMove(
            carroll, {}, retreat.x, retreat.y, 0, "run", 0.5, "swarm_bait_kite"
        )
        T.equal(#moves, 1, "recorded combat move request")
        T.equal(moves[1].mode, "walk",
            "limping leg-injured NPC downgrades combat run request to walk")

        -- Verify stall timer pauses during throttled animation frames.
        state.phase = "retreat"
        state.goalX = 5.5
        state.goalY = 1.5
        state.goalZ = 0
        state.goalMode = "walk"
        state.goalStopDistance = 0.5
        state.lastX = 1.5
        state.lastY = 1.5
        state.lastProgressAt = now
        state.refreshAt = now + 5000
        local throttledBody = {
            getX = function() return 1.5 end,
            getY = function() return 1.5 end,
            isAnimationUpdatingThisFrame = function() return false end,
        }
        now = now + 2000
        local cont, contReason = PNC.CombatTactics.Internal.ContinueLockedRetreat(
            carroll, throttledBody, target, state, now
        )
        T.equal(cont, true, "retreat does not stall during throttled animation frames")
        T.truthy(contReason ~= "retreat_stalled", "no false retreat_stalled on throttled frame")
    end)

    T.test("melee engagement pivots to an isolated perimeter straggler instead of freezing in holding_outside_swarm", function()
        local now = 10000
        local movedTo = nil
        local combatTargets = {}
        local zombieEntries = {
            -- 4-zombie dense pack around (4, 0)
            { zombieId = "z_pack_1", x = 4.0, y = 0.0, z = 0, distSq = 16.0, visible = true },
            { zombieId = "z_pack_2", x = 4.5, y = 0.3, z = 0, distSq = 20.34, visible = true },
            { zombieId = "z_pack_3", x = 4.2, y = -0.5, z = 0, distSq = 17.89, visible = true },
            { zombieId = "z_pack_4", x = 3.8, y = 0.4, z = 0, distSq = 14.6, visible = true },
            -- Isolated perimeter straggler at (0, 3.0)
            { zombieId = "z_straggler", x = 0.0, y = 3.0, z = 0, distSq = 9.0, visible = true },
        }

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
                GetZombieCandidatesAt = function(x, y)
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
            SpatialIndex = { QueryNPCs = function() return {} end },
            TraversalQuery = {
                CanOccupy = function() return true end,
                CanStep = function() return true end,
            },
            Equipment = {
                Describe = function()
                    return { combatModeResolved = "melee", weaponStatus = "melee_ready", hasWeapon = true }
                end,
                ApplyCombatState = function() end,
            },
            Stamina = {
                GetRatio = function() return 1.0 end,
                CanSpendAttack = function() return true end,
            },
            Combat = {
                TryMelee = function() return false, "target_out_of_range" end,
                PumpAttackAction = function() return false, nil end,
                FaceTarget = function() end,
            },
            BehaviorCommon = {
                SetCombatDebug = function(rec, _, reason) rec.runtime.lastDebugReason = reason end,
                SetCombatTarget = function(rec, tgt, reason)
                    rec.runtime.target = tgt
                    combatTargets[#combatTargets + 1] = { id = tgt.zombieId, reason = reason }
                    return true
                end,
                ClearCombatTarget = function(rec) rec.runtime.target = nil end,
                HaltMovement = function() end,
                ResolveCombatApproachMode = function(_, mode) return mode or "walk" end,
                MoveRecord = function(rec, _, x, y, z, mode, stopDist, reason)
                    movedTo = { x = x, y = y, z = z, reason = reason }
                    return true
                end,
            },
        }

        T.load("ProjectHoomans", "shared", "PNC/Core/Base/PNC_Constants.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Combat/CombatTactics/PNC_Combat_Tactics.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Combat/PNC_Combat_Engagement.lua")

        local npc = {
            id = "npc_carroll",
            x = 0, y = 0, z = 0,
            alive = true,
            presenceState = PNC.Const.PRESENCE_LIVE,
            stamina = { current = 130, max = 130 },
            health = { current = 80, max = 100, state = "normal" },
            runtime = {},
        }
        local body = { getX = function() return 0 end, getY = function() return 0 end }
        local packTarget = {
            kind = "zombie",
            zombieId = "z_pack_1",
            x = 4.0, y = 0.0, z = 0,
            distSq = 16.0,
            visible = true,
        }

        local handled = PNC.CombatEngagement.Tick(npc, body, packTarget)
        T.equal(handled, true, "melee engagement tick handled cleanly")
        T.truthy(npc.runtime.target ~= nil and npc.runtime.target.zombieId == "z_straggler",
            "pivoted off the 4-zombie pack onto the isolated perimeter straggler")
        T.truthy(movedTo ~= nil and movedTo.y == 3.0,
            "NPC moved to engage the isolated straggler instead of freezing in holding_outside_swarm")
        T.truthy(npc.runtime.lastDebugReason ~= "holding_outside_swarm",
            "did not stall in holding_outside_swarm")
    end)

    T.test("Engaging no-progress watchdog suppresses stalled target after 1.8s and activity status distinguishes Alerted/Repositioning/Engaging", function()
        local now = 5000
        local suppressed = nil
        local clearedReason = nil

        PNC = {
            Core = {
                Now = function() return now end,
                IsAuthority = function() return true end,
                DistanceSq = function(ax, ay, bx, by)
                    local dx = (tonumber(ax) or 0) - (tonumber(bx) or 0)
                    local dy = (tonumber(ay) or 0) - (tonumber(by) or 0)
                    return (dx * dx) + (dy * dy)
                end,
                LogRecordDebug = function() end,
            },
            Perception = {
                SuppressUnreachableAssist = function(_, tgt, _, ttl)
                    suppressed = { id = tgt.zombieId, ttl = ttl }
                    return true
                end,
            },
            Equipment = {
                Describe = function()
                    return { combatModeResolved = "melee", weaponStatus = "melee_ready", hasWeapon = true }
                end,
                ApplyCombatState = function() end,
            },
            Combat = {
                TryMelee = function() return false, "blocked_edge" end,
                PumpAttackAction = function() return false, nil end,
            },
            BehaviorCommon = {
                SetCombatDebug = function() end,
                ClearCombatTarget = function(rec, reason)
                    clearedReason = reason
                    rec.runtime.target = nil
                end,
                HaltMovement = function() end,
                ResolveCombatApproachMode = function(_, m) return m end,
                MoveRecord = function() return false end,
            },
        }

        T.load("ProjectHoomans", "shared", "PNC/Core/Base/PNC_Constants.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Combat/PNC_Combat_Engagement.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Activities/PNC_ActivityStatus.lua")

        local npc = {
            id = "npc_stuck",
            x = 5, y = 5, z = 0,
            alive = true,
            runtime = {},
        }
        local body = { getX = function() return 5 end, getY = function() return 5 end }
        local target = { kind = "zombie", zombieId = "z_behind_fence", x = 5, y = 8, z = 0, distSq = 9, visible = true }
        npc.runtime.target = target

        -- Honest ActivityStatus checks
        local engagingStatus = PNC.ActivityStatus.Build(npc)
        T.equal(engagingStatus.activityId, "engaging", "normal combat target resolves to Engaging")

        npc.runtime.retreatMode = true
        local repoStatus = PNC.ActivityStatus.Build(npc)
        T.equal(repoStatus.activityId, "repositioning", "active retreat resolves to Repositioning")
        npc.runtime.retreatMode = false

        npc.runtime.threatGuard = { phase = "alerted" }
        local alertStatus = PNC.ActivityStatus.Build(npc)
        T.equal(alertStatus.activityId, "alerted", "alerted ThreatGuard phase resolves to Alerted")
        npc.runtime.threatGuard = nil

        -- Tick 1 seeds progress watchdog
        T.equal(PNC.CombatEngagement.Tick(npc, body, target), true, "initial tick seeds watchdog")
        T.equal(suppressed, nil, "not suppressed before timeout")

        -- Advance 2000ms with zero attacks and zero movement
        now = now + 2000
        local stillEngaging = PNC.CombatEngagement.Tick(npc, body, target)
        T.equal(stillEngaging, false, "no-progress watchdog exits stalled Engaging state")
        T.equal(clearedReason, "combat_no_progress_watchdog", "cleared stalled combat target")
        T.truthy(suppressed ~= nil and suppressed.id == "z_behind_fence",
            "temporarily suppressed unreachable target so NPC can pivot cleanly")
    end)
end)

T.finish("combat.combat_deadlock_and_footwork")
