-- @allow-fault-injection: isolated unit seam stubs for Phase R3 reusable CombatConstraints hook (push_only / hold_fire / breakOnDamage), universal TryShove, personality styles, ally-in-distress peel, winded defensive shove, backup melee swap, and CanStep-validated fire-lane strafe
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("combat.combat_constraints_and_squad_tactics", function()
    T.test("push_only constraint blocks lethal melee/ranged, executes shoves in range, holds/backpedals outside, and breaks cleanly on damage or expiry", function()
        local now = 10000
        local meleeCalls = 0
        local rangedCalls = 0
        local shoveCalls = 0
        local barkCalls = 0
        local avoidCalls = 0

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
                Clamp = function(v, lo, hi)
                    if v < lo then return lo end
                    if v > hi then return hi end
                    return v
                end,
            },
            Equipment = {
                Describe = function()
                    return { combatModeResolved = "melee", weaponStatus = "melee_ready", hasWeapon = true }
                end,
                ApplyCombatState = function() end,
            },
            Combat = {
                TryMelee = function()
                    meleeCalls = meleeCalls + 1
                    return true, "melee_attack_started"
                end,
                TryRanged = function()
                    rangedCalls = rangedCalls + 1
                    return true, "ranged_attack_started"
                end,
                TryShove = function(_, _, _, reason)
                    shoveCalls = shoveCalls + 1
                    return true, reason or "shove_started"
                end,
                PumpAttackAction = function() return false, nil end,
                FaceTarget = function() end,
            },
            CombatTactics = {
                AvoidThreat = function()
                    avoidCalls = avoidCalls + 1
                    return true, "push_only_keep_distance"
                end,
                ClearRetreatState = function() end,
            },
            BehaviorCommon = {
                SetCombatDebug = function(rec, _, reason) rec.runtime.lastDebugReason = reason end,
                ClearCombatTarget = function(rec) rec.runtime.target = nil end,
                HaltMovement = function() end,
                ResolveCombatApproachMode = function(_, m) return m end,
                MoveRecord = function() return true end,
            },
        }

        T.load("ProjectHoomans", "shared", "PNC/Core/Base/PNC_Constants.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Combat/PNC_Combat_Constraints.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Combat/PNC_Combat_Engagement.lua")

        local npc = { id = "npc_sara", x = 0, y = 0, z = 0, alive = true, runtime = {} }
        local body = { getX = function() return 0 end, getY = function() return 0 end }
        local turnedAlly = {
            kind = "zombie",
            zombieId = "z_carroll_reanim",
            x = 1.0, y = 0.0, z = 0,
            distSq = 1.0,
            visible = true,
        }

        local okSet = PNC.Combat.SetTargetConstraint(npc, turnedAlly, {
            mode = "push_only",
            reason = "turned_ally_hesitation",
            durationMs = 3000,
            breakOnDamage = true,
            barkEvent = function() barkCalls = barkCalls + 1 end,
        }, now)
        T.equal(okSet, true, "SetTargetConstraint registers push_only override")

        -- 1. Inside shove range: shoves instead of lethal melee, barks once.
        T.equal(PNC.CombatEngagement.Tick(npc, body, turnedAlly), true, "engagement tick handled under push_only")
        T.equal(shoveCalls, 1, "push_only executes TryShove inside shove range")
        T.equal(meleeCalls, 0, "push_only blocks lethal TryMelee")
        T.equal(rangedCalls, 0, "push_only blocks TryRanged")
        T.equal(barkCalls, 1, "push_only fires hesitation bark once")

        -- 2. At mid-close range (2.2 tiles): backpedals cleanly, no second bark, still 0 lethal swings.
        turnedAlly.x = 2.2
        turnedAlly.distSq = 4.84
        T.equal(PNC.CombatEngagement.Tick(npc, body, turnedAlly), true, "engagement tick keeps distance under push_only")
        T.equal(avoidCalls, 1, "push_only backpedals cleanly between 1.35 and 3.0 tiles")
        T.equal(barkCalls, 1, "hesitation bark does not repeat")
        T.equal(meleeCalls, 0, "lethal melee still blocked")

        -- 3. Taking damage from the target breaks the constraint immediately and marks it resolved.
        local broke = PNC.Combat.BreakConstraintOnDamage(npc, {
            attackerKind = "zombie",
            attackerZombieId = "z_carroll_reanim",
        }, now + 500)
        T.equal(broke, true, "BreakConstraintOnDamage snaps hesitation when hit by constrained target")
        T.equal(PNC.CombatConstraints.WasResolved(npc, turnedAlly), true,
            "broken constraint is recorded as resolved so one-shot hesitation will not re-arm")

        -- 4. Next tick resumes normal lethal melee immediately.
        turnedAlly.x = 1.0
        turnedAlly.distSq = 1.0
        now = now + 600
        T.equal(PNC.CombatEngagement.Tick(npc, body, turnedAlly), true, "normal combat resumes after break")
        T.equal(meleeCalls, 1, "lethal TryMelee fires once constraint breaks")
    end)

    T.test("universal TryShove supports human NPC targets non-lethally and provider registry resolves priority order", function()
        local now = 5000
        local staggerApplied = false
        local targetCancelled = false
        local builtAction = nil

        PNC = {
            Core = {
                Now = function() return now end,
                IsAuthority = function() return true end,
            },
            Const = {
                COMBAT_SHOVE_RANGE = 1.35,
                INCAP_SHOVE_COOLDOWN_MS = 500,
                DEBUG_COMBAT_HOLD_MS = 1000,
                UNARMED_DAMAGE = 4,
            },
            Registry = {
                Get = function(id)
                    if id == "npc_target" then return { id = "npc_target", alive = true, runtime = {} } end
                    return nil
                end,
                GetLiveZombie = function(id)
                    if id == "npc_target" then
                        return {
                            isDead = function() return false end,
                            setStaggerBack = function(_, v) staggerApplied = v == true end,
                            setHitForce = function() end,
                        }
                    end
                    return nil
                end,
            },
            Stamina = {
                CanSpendAttack = function() return false end,
            },
            Combat = {
                Internal = {
                    ATTACK_TIMINGS = { shove = { hitDelay = 180, duration = 850 } },
                    canAttack = function() return true end,
                    faceTarget = function() end,
                    buildAttackAction = function(_, target, attackKind, attackType, anim, damage)
                        builtAction = { target = target, attackKind = attackKind, attackType = attackType, anim = anim, damage = damage }
                    end,
                },
                CancelAttackAction = function() targetCancelled = true end,
            },
        }

        T.load("ProjectHoomans", "shared", "PNC/Core/Combat/PNC_Combat_Unarmed.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Combat/PNC_Combat_Melee.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Combat/PNC_Combat_Constraints.lua")

        local npc = { id = "npc_guard", x = 0, y = 0, z = 0, runtime = {} }
        local body = { getX = function() return 0 end, getY = function() return 0 end }
        local humanTarget = { kind = "npc", id = "npc_target", x = 1.0, y = 0, z = 0, distSq = 1.0 }

        local shoved, reason = PNC.Combat.TryShove(npc, body, humanTarget, "constraint_push_only")
        T.equal(shoved, true, "TryShove accepts human NPC targets and bypasses stamina lockout for constraint_push_only")
        T.equal(reason, "constraint_push_only", "preserves shove reason")
        T.truthy(builtAction ~= nil and builtAction.damage == 0, "human shove deals 0 lethal damage")

        local targetBody = PNC.Registry.GetLiveZombie("npc_target")
        local applied = PNC.CombatUnarmed.ApplyHumanShove(body, targetBody, PNC.Registry.Get("npc_target"))
        T.equal(applied, true, "ApplyHumanShove applies non-lethal stagger")
        T.equal(staggerApplied, true, "target body staggered back")
        T.equal(targetCancelled, true, "target active attack interrupted")

        -- Provider priority check
        PNC.Combat.RegisterActionConstraintProvider("low_pri", 40, function(_, _, _, scratch)
            scratch.mode = "hold_fire"
            scratch.reason = "low_pri_hold"
            return scratch
        end)
        PNC.Combat.RegisterActionConstraintProvider("high_pri", 90, function(_, _, _, scratch)
            scratch.mode = "push_only"
            scratch.reason = "standoff_push"
            return scratch
        end)
        local resolved = PNC.Combat.ResolveActionConstraint(npc, humanTarget, now)
        T.truthy(resolved ~= nil and resolved.mode == "push_only" and resolved.reason == "standoff_push",
            "highest-priority registered constraint provider wins")
    end)

    T.test("personality combat styles, ally-in-distress peel, winded defensive shove, backup melee swap, and CanStep fire-lane strafe", function()
        local now = 20000
        local zombieEntries = {
            -- Dense swarm at (5, 0)
            { zombieId = "z_s1", x = 5.0, y = 0.0, z = 0, distSq = 25.0, visible = true },
            { zombieId = "z_s2", x = 5.3, y = 0.2, z = 0, distSq = 28.13, visible = true },
            { zombieId = "z_s3", x = 4.9, y = -0.3, z = 0, distSq = 24.1, visible = true },
            -- Isolated zombie already dogpiled by 2 allies at (0, 3.0)
            { zombieId = "z_dogpiled", x = 0.0, y = 3.0, z = 0, distSq = 9.0, visible = true },
            -- Zombie biting distressed (winded + bandaging) ally Arturo at (-3.5, 0)
            { zombieId = "z_on_arturo", x = -3.5, y = 0.0, z = 0, distSq = 12.25, visible = true },
        }
        local nearbyNPCs = {
            { id = "npc_arturo", x = -3.2, y = 0.2, z = 0, alive = true, tacticalClass = "colonist",
              runtime = { combatRetreat = { lowStaminaPhase = "recover" } } },
            { id = "npc_wally", x = 0.5, y = 2.5, z = 0, alive = true, tacticalClass = "colonist",
              runtime = { target = { kind = "zombie", zombieId = "z_dogpiled" } } },
            { id = "npc_ora", x = -0.5, y = 2.5, z = 0, alive = true, tacticalClass = "colonist",
              runtime = { target = { kind = "zombie", zombieId = "z_dogpiled" } } },
        }
        local fallbackSwaps = 0
        local weaponState = { combatModeResolved = "melee", weaponStatus = "unarmed", hasWeapon = false }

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
                GetZombieCandidatesAt = function() return {} end,
                IsAssistTargetSuppressed = function() return false end,
            },
            SpatialIndex = { QueryNPCs = function() return nearbyNPCs end },
            TraversalQuery = {
                CanOccupy = function() return true end,
                CanStep = function(ax, ay, _, bx, by)
                    -- Block lateral strafing to both sides when x == 100 (narrow corridor)
                    if ax == 100 then return false end
                    return true
                end,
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
                Describe = function() return weaponState end,
                ApplyCombatState = function() end,
                ActivateMeleeFallback = function()
                    fallbackSwaps = fallbackSwaps + 1
                    weaponState = { combatModeResolved = "melee", weaponStatus = "melee_fallback", hasWeapon = true }
                    return true, "switched_to_melee"
                end,
            },
            Combat = {
                TryMelee = function() return true, "melee_attack_started" end,
                PumpAttackAction = function() return false, nil end,
                FaceTarget = function() end,
            },
            BehaviorMoveIntent = {
                RequestMove = function() return true end,
                Hold = function() return true end,
                ReleaseLock = function() return true end,
            },
            BehaviorCommon = {
                SetCombatDebug = function() end,
                SetCombatTarget = function(rec, tgt) rec.runtime.target = tgt; return true end,
                ClearCombatTarget = function(rec) rec.runtime.target = nil end,
                HaltMovement = function() end,
                ResolveCombatApproachMode = function(_, m) return m end,
                MoveRecord = function() return true end,
            },
        }

        T.load("ProjectHoomans", "shared", "PNC/Core/Base/PNC_Constants.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Combat/CombatTactics/PNC_Combat_Tactics.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Combat/PNC_Combat_Engagement.lua")

        -- 1. Personality style archetypes
        local loyalNpc = {
            id = "npc_loyal", x = 0, y = 0, z = 0, alive = true, tacticalClass = "colonist",
            presenceState = PNC.Const.PRESENCE_LIVE,
            personality = { bravery = 0.65, aggression = 0.45, loyalty = 0.85, compassion = 0.80 },
            stamina = { current = 130, max = 130 },
            health = { current = 90, max = 100, state = "normal" },
            runtime = {},
        }
        local style = PNC.CombatTactics.GetCombatStyleProfile(loyalNpc, now)
        T.equal(style.archetype, "loyal", "high loyalty/compassion resolves to loyal combat archetype")
        T.truthy(style.allyPeelBonus >= 2.0, "loyal archetype carries strong ally-peel pull")

        -- 2. Ally-in-distress peel + anti-dogpile target selection
        local best = PNC.CombatTactics.FindBestTacticalZombieTarget(
            loyalNpc, { kind = "zombie", zombieId = "z_s1" }, 3, 10.0
        )
        T.truthy(best ~= nil and best.zombieId == "z_on_arturo",
            "peels zombie threatening winded ally Arturo instead of dogpiling z_dogpiled")
        T.equal(best.pivotReason, "ally_peel", "records ally_peel pivot telemetry")

        -- 3. Winded survival reflex shove when zombie closes inside shove range
        local windedNpc = {
            id = "npc_winded", x = 0, y = 0, z = 0, alive = true,
            presenceState = PNC.Const.PRESENCE_LIVE,
            stamina = { current = 20, max = 130 },
            health = { current = 80, max = 100, state = "normal" },
            runtime = { combatRetreat = { lowStaminaPhase = "recover" } },
        }
        local closeZombie = { kind = "zombie", zombieId = "z_close", x = 1.0, y = 0, z = 0, distSq = 1.0 }
        local moved, decReason, decAction = PNC.CombatTactics.PreAttackDecision(
            windedNpc, { getX = function() return 0 end, getY = function() return 0 end },
            closeZombie, "melee", { hasWeapon = true }
        )
        T.equal(moved, false, "winded defensive shove yields to shove execution rather than turning back to run")
        T.equal(decAction, "shove", "winded survival reflex requests defensive shove")
        T.equal(decReason, "winded_defensive_shove", "tags winded_defensive_shove decision")

        -- 4. Mid-fight backup melee weapon swap when primary broke (hasWeapon == false)
        T.equal(PNC.CombatEngagement.Tick(loyalNpc, { getX = function() return 0 end, getY = function() return 0 end }, closeZombie), true,
            "melee tick succeeds")
        T.equal(fallbackSwaps, 1, "unarmed melee tick swaps to intact backup melee weapon via ActivateMeleeFallback")

        -- 5. CanStep-validated RepositionForClearShot refuses to strafe across fences/walls
        local shooter = { id = "npc_shooter", x = 100, y = 0, z = 0, alive = true, runtime = {} }
        local strafed, strafeReason = PNC.CombatTactics.RepositionForClearShot(
            shooter, { getX = function() return 100 end, getY = function() return 0 end },
            { kind = "zombie", zombieId = "z1", x = 100, y = 6, z = 0, distSq = 36 }
        )
        T.equal(strafed, false, "RepositionForClearShot rejects strafe when both flanks fail CanStep")
        T.equal(strafeReason, "fire_lane_strafe_blocked", "returns fire_lane_strafe_blocked")
    end)
end)

T.finish("combat.combat_constraints_and_squad_tactics")
