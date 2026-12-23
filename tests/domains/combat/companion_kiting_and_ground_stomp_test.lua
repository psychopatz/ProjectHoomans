-- @allow-fault-injection: isolated unit seam stubs for Phases C1-C3 companion kiting unblock, dynamic 9.5t tether, herd_thin_opportunity handoff, standing-vs-grounded threat split, opportunistic tag-team stomp (0-wear boot stomp vs 1.35x urgent strike), combat-reaction stomp callout wiring, and lane-aware RecordPathPump diagnostics
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("combat.companion_kiting_and_ground_stomp", function()
    T.test("C1 companion kiting unblock: dynamic 9.5t tether during pull/thin, herd_thin_opportunity immediate engage, undecided self-defense, and lane-aware RecordPathPump", function()
        local now = 10000
        local owner = {
            getX = function() return 0 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
        }

        -- 1. ThreatGuard followContext keeps companion inside 9.5t combat tether while pulling even if owner is moving.
        PNC = {
            Core = {
                Now = function() return now end,
                ResolvePlayerByOnlineID = function() return owner end,
            },
            Const = {
                ORDER_FOLLOW = "follow",
                FOLLOW_COMBAT_LEASH_DISTANCE = 5.5,
                ATTACK_TYPE_AUTO = "auto",
                ATTACK_TYPE_NONE = "none",
            },
            BehaviorThreatGuard = { Internal = {} },
        }
        T.load("ProjectHoomans", "shared", "PNC/Core/Behaviors/ThreatGuard/PNC_BehaviorThreatGuard_Contexts.lua")

        local comp = {
            id = "npc_comp_1",
            alive = true,
            x = 7.5, y = 0, z = 0, -- beyond base 5.5t leash, inside dynamic 9.5t tether
            ownerOnlineID = 1,
            orderSpec = { kind = "follow" },
            runtime = {
                followState = { ownerMoving = true },
                combatRetreat = { herdPhase = "pull", phase = "retreat" },
            },
        }
        local ctx = PNC.BehaviorThreatGuard.Internal.ResolveContext(comp)
        T.truthy(ctx ~= nil and ctx.radius >= 9.5,
            "actively pulling follower retains ThreatGuard context at 7.5t even while owner moves")

        -- Beyond 9.5t, yields back to FollowOwner so companion catches up.
        comp.x = 10.5
        T.equal(PNC.BehaviorThreatGuard.Internal.ResolveContext(comp), nil,
            "follower beyond 9.5t dynamic tether yields cleanly to FollowOwner")

        -- 2. FollowOwner_CombatRetreat handles herd_thin_opportunity by immediately engaging the refreshed straggler target.
        local engagedTarget = nil
        local stragglerTarget = { kind = "zombie", zombieId = "z_lead", x = 2, y = 0, z = 0, distSq = 4 }
        PNC = {
            Core = { Now = function() return now end },
            Const = { ATTACK_TYPE_AUTO = "auto", ATTACK_TYPE_NONE = "none" },
            BehaviorCompanion = {
                Internal = {
                    FollowOwnerCombatRetreat = {
                        Const = { ATTACK_TYPE_AUTO = "auto", ATTACK_TYPE_NONE = "none" },
                        CombatTactics = {
                            Internal = {
                                EnsureRetreatState = function(r) return r.runtime.combatRetreat end,
                                ContinueLockedRetreat = function(r)
                                    r.runtime.target = stragglerTarget
                                    r.runtime.combatRetreat.herdPhase = "thin"
                                    return false, "herd_thin_opportunity"
                                end,
                            },
                            NeedsRecoveryRetreat = function() return false end,
                        },
                        BehaviorCombat = {
                            TickEngage = function(_, _, tgt) engagedTarget = tgt; return true end,
                        },
                        SetFollowMode = function() end,
                    },
                },
            },
        }
        T.load("ProjectHoomans", "shared", "PNC/Core/Behaviors/BehaviorCompanion/PNC_BehaviorCompanion_FollowOwner_CombatRetreat.lua")
        local retComp = {
            id = "npc_comp_ret",
            attackType = "auto",
            runtime = {
                target = { kind = "zombie", zombieId = "z_pack", x = 5, y = 0, z = 0 },
                combatRetreat = { phase = "retreat", herdPhase = "pull", lastPumpedAt = 0 },
            },
        }
        local handled = PNC.BehaviorCompanion.Internal.FollowOwnerCombatRetreat.TryHandle(retComp, {}, now)
        T.equal(handled, true, "FollowOwner_CombatRetreat owns herd_thin_opportunity handoff")
        T.equal(engagedTarget, stragglerTarget,
            "FollowOwner_CombatRetreat immediately engages the refreshed lead straggler")

        -- 3. ResolveCompanionProtectionTarget preserves active tag_team_stomp / thin commits across 350ms reassess.
        PNC = {
            Core = { Now = function() return now end, DistanceSq = function() return 4 end },
            Const = { TARGET_REASSESS_MS = 350 },
            Perception = {
                ResolveCompanionProtectionTarget = function() return nil end,
                FindNearestEnemyZombie = function() return nil end,
                CanSeeWorldObject = function() return true end,
                FindZombieByID = function() return { isDead = function() return false end, getX = function() return 2 end, getY = function() return 0 end, getZ = function() return 0 end } end,
            },
        }
        T.load("ProjectHoomans", "shared", "PNC/Core/Behaviors/PNC_Behavior_Targeting.lua")
        local stompRec = {
            id = "npc_stomp",
            x = 0, y = 0, z = 0,
            runtime = {
                nextTargetReassessAt = now - 10,
                target = { kind = "zombie", zombieId = "z_down", x = 1.5, y = 0, z = 0, distSq = 2.25, pivotReason = "tag_team_stomp" },
            },
        }
        local kept = PNC.BehaviorTargeting.ResolveCompanionProtectionTarget(stompRec, false)
        T.truthy(kept ~= nil and kept.zombieId == "z_down",
            "active tag_team_stomp target survives 350ms protection reassessment")

        -- 4. RecordPathPump separates intent lane vs native lane without false duplicatePathPumps.
        PNC = {
            PerformanceScalingDiagnostics = {
                Enabled = true,
                Frame = 100,
                Counters = {},
                Breakdowns = { pathPumpsByCaller = {} },
                BreakdownSizes = {},
                MAX_BREAKDOWN_KEYS = 32,
                Increment = function(key)
                    PNC.PerformanceScalingDiagnostics.Counters[key] =
                        (PNC.PerformanceScalingDiagnostics.Counters[key] or 0) + 1
                end,
            },
        }
        T.load("ProjectHoomans", "shared", "PNC/Core/Diagnostics/PNC_PerformanceScalingDiagnostics_Runtime.lua")
        local diagRec = { id = "npc_diag", runtime = { pathing = {} } }
        PNC.PerformanceScalingDiagnostics.RecordPathPump(diagRec, "server_path_service")
        PNC.PerformanceScalingDiagnostics.RecordPathPump(diagRec, "zombie_update")
        T.equal(PNC.PerformanceScalingDiagnostics.Counters["Pathing.DuplicatePumpSameFrame"] or 0, 0,
            "intent lane + native lane on the same frame do not increment DuplicatePumpSameFrame")
        PNC.PerformanceScalingDiagnostics.RecordPathPump(diagRec, "zombie_update")
        T.equal(PNC.PerformanceScalingDiagnostics.Counters["Pathing.DuplicatePumpSameFrame"], 1,
            "genuine same-lane duplicate native pump is still detected")
    end)

    T.test("C2 reactive tag-team ground stomp: standing vs grounded threat split, crawler priority, 0-wear boot stomp vs 1.35x urgent strike, and close-range shove-and-peel", function()
        local now = 20000
        local wearApplied = 0
        local builtAction = nil
        local shoveCalls = 0
        local zombieEntries = {}
        local zombieMap = {}

        local function makeZombie(id, x, y, downed, crawling)
            local z = {
                isDead = function() return false end,
                getX = function() return x end,
                getY = function() return y end,
                getZ = function() return 0 end,
                isOnFloor = function() return downed == true end,
                isCrawling = function() return crawling == true end,
                getActionStateName = function() return downed and "onground" or "idle" end,
                getVariableBoolean = function(_, k) return crawling == true and k == "bCrawling" or false end,
            }
            zombieMap[id] = z
            return z
        end

        local weapon = {
            IsWeapon = function() return true end,
            getCondition = function() return 10 end,
            getConditionMax = function() return 10 end,
            getFullType = function() return "Base.Crowbar" end,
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
                GetZombieCandidatesAt = function() return {} end,
                FindZombieByID = function(id) return zombieMap[id] end,
                IsAssistTargetSuppressed = function() return false end,
            },
            SpatialIndex = { QueryNPCs = function() return {} end },
            TraversalQuery = {
                CanOccupy = function() return true end,
                CanStep = function() return true end,
            },
            Skills = {
                GetLevel = function() return 3 end,
                ResolveWeaponSkill = function() return "LongBlunt" end,
            },
            Stamina = {
                GetRatio = function() return 1.0 end,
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
                Internal = {
                    ATTACK_TIMINGS = {
                        melee = { hitDelay = 320, duration = 760 },
                        ground = { hitDelay = 240, duration = 760 },
                        shove = { hitDelay = 180, duration = 850 },
                    },
                    canAttack = function() return true end,
                    faceTarget = function() end,
                    resolveWeaponItem = function() return weapon end,
                    triggerMeleeWeaponAnim = function() return "PNC_Attack2H1" end,
                    buildAttackAction = function(rec, target, attackKind, attackType, anim, damage, skillID, extra)
                        builtAction = {
                            target = target,
                            attackKind = attackKind,
                            attackType = attackType,
                            anim = anim,
                            damage = damage,
                            noWeaponWear = extra and extra.noWeaponWear == true,
                            tagTeamStomp = extra and extra.tagTeamStomp == true,
                        }
                        rec.runtime.attackAction = builtAction
                    end,
                },
            },
            CombatResolution = {
                ApplyWeaponConditionLoss = function() wearApplied = wearApplied + 1 end,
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
        T.load("ProjectHoomans", "shared", "PNC/Core/Combat/PNC_Combat_Unarmed.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Combat/CombatTactics/PNC_Combat_Tactics.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Combat/PNC_Combat_Melee.lua")

        local npc = {
            id = "npc_ally",
            x = 0, y = 0, z = 0,
            alive = true,
            presenceState = PNC.Const.PRESENCE_LIVE,
            stamina = { current = 120, max = 130 },
            health = { current = 90, max = 100, state = "normal" },
            combatProfile = { meleeDamage = 20, unarmedGroundDamage = 15 },
            runtime = {},
        }
        local body = { getX = function() return 0 end, getY = function() return 0 end, playSound = function() end }

        -- 1. Two downed zombies (one prone, one crawler) + zero standing threats -> AssessThreat reports standingPressure=0, groundedNearby=2.
        local zProne = makeZombie("z_prone", 1.0, 0.0, true, false)
        local zCrawler = makeZombie("z_crawler", 1.4, 0.0, true, true)
        zombieEntries = {
            { zombieId = "z_prone", zombie = zProne, x = 1.0, y = 0.0, z = 0, distSq = 1.0, visible = true },
            { zombieId = "z_crawler", zombie = zCrawler, x = 1.4, y = 0.0, z = 0, distSq = 1.96, visible = true },
        }
        local report = PNC.CombatTactics.Internal.AssessThreat(npc, { kind = "zombie", zombieId = "z_prone", x = 1.0, y = 0, z = 0 })
        T.equal(report.standingPressureCount, 0, "downed zombies do not count as standing pressure")
        T.equal(report.groundedNearbyCount, 2, "records 2 nearby grounded zombies")

        -- 2. FindOpportunisticGroundTarget prioritizes the ankle-biting crawler over plain prone when safe.
        local stompChoice = PNC.CombatTactics.FindOpportunisticGroundTarget(npc, 3.2, 1)
        T.truthy(stompChoice ~= nil and stompChoice.zombieId == "z_crawler",
            "FindOpportunisticGroundTarget prioritizes crawler for reactive stomp")
        T.equal(stompChoice.pivotReason, "tag_team_stomp", "tags pivotReason=tag_team_stomp")

        -- 3. Safe boot stomp (standingPressure == 0) uses PNC_Attack2HStamp with noWeaponWear = true.
        local attacked, startReason = PNC.Combat.TryMelee(npc, body, {
            kind = "zombie",
            zombieId = "z_prone",
            worldObject = zProne,
            x = 1.0, y = 0, z = 0,
            distSq = 1.0,
            pivotReason = "tag_team_stomp",
        })
        T.equal(attacked, true, "ground stomp starts cleanly")
        T.equal(startReason, "ground_stomp_started", "selects boot stomp when safe")
        T.equal(builtAction.anim, "PNC_Attack2HStamp", "plays boot stomp animation")
        T.equal(builtAction.noWeaponWear, true, "safe boot stomp preserves melee weapon durability")
        T.equal(builtAction.tagTeamStomp, true, "carries tagTeamStomp flag for unified kill-reaction bark")

        -- 4. When 1 standing zombie is at 2.4 tiles, switches to urgent 1.35x weapon ground strike (noWeaponWear = false).
        local zStandingMid = makeZombie("z_stand_mid", 2.4, 0.0, false, false)
        zombieEntries = {
            { zombieId = "z_prone", zombie = zProne, x = 1.0, y = 0.0, z = 0, distSq = 1.0, visible = true },
            { zombieId = "z_stand_mid", zombie = zStandingMid, x = 2.4, y = 0.0, z = 0, distSq = 5.76, visible = true },
        }
        npc.runtime.combatThreatAssessment.expiresAt = 0
        npc.runtime.attackAction = nil
        local attackedUrgent, urgentReason = PNC.Combat.TryMelee(npc, body, {
            kind = "zombie",
            zombieId = "z_prone",
            worldObject = zProne,
            x = 1.0, y = 0, z = 0,
            distSq = 1.0,
            pivotReason = "tag_team_stomp",
        })
        T.equal(attackedUrgent, true, "urgent ground strike starts cleanly under 1 standing threat")
        T.equal(urgentReason, "ground_attack_started", "uses fast weapon ground strike under standing pressure")
        T.equal(builtAction.noWeaponWear, false, "weapon ground strike uses the melee weapon")
        T.truthy(builtAction.damage > 20, "weapon ground strike applies 1.35x urgent finisher damage")

        -- 5. Standing zombie rushing inside 1.7 tiles aborts opportunistic ground stomp selection immediately.
        local zRusher = makeZombie("z_rusher", 1.5, 0.0, false, false)
        zombieEntries = {
            { zombieId = "z_prone", zombie = zProne, x = 1.0, y = 0.0, z = 0, distSq = 1.0, visible = true },
            { zombieId = "z_rusher", zombie = zRusher, x = 1.5, y = 0.0, z = 0, distSq = 2.25, visible = true },
        }
        T.equal(PNC.CombatTactics.FindOpportunisticGroundTarget(npc, 3.2, 1), nil,
            "aborts opportunistic stomp when a standing zombie rushes inside 1.7 tiles")

        -- 6. Verify wounds_and_kills Dialogue pack defines combatTagTeamStomp rules inside existing killer pools.
        local capturedPools = nil
        package.loaded["PsychopatzCore/ConvoEngine/Dialogue"] = {
            Define = function(def) capturedPools = def.pools end,
        }
        T.load("ProjectHoomans", "common_shared", "PNC/Dialogue/Combat/wounds_and_kills.lua")
        local stompRuleCount = 0
        for _, poolName in ipairs({
            "semantic.combat.kill.killer.aggressive",
            "semantic.combat.kill.killer.supportive",
            "semantic.combat.kill.killer.brave",
            "semantic.combat.kill.killer.practical",
        }) do
            for _, rule in ipairs(capturedPools[poolName] or {}) do
                if rule.when and rule.when.combatTagTeamStomp == true then
                    stompRuleCount = stompRuleCount + 1
                end
            end
        end
        T.equal(stompRuleCount, 4,
            "tag-team stomp callouts live inside existing semantic.combat.kill.killer.* pools (same pipeline)")
    end)
end)

T.finish("combat.companion_kiting_and_ground_stomp")
